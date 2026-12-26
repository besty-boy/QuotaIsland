import Foundation
import SQLite3

/// Collecteur pour OpenCode.
///
/// Lit en lecture seule la base SQLite `~/.local/share/opencode/opencode.db` (compatible WAL)
/// avec repli automatique sur les anciens fichiers JSON `~/.local/share/opencode/storage/message/`.
public struct OpenCodeCollector: ProviderCollector {
    public let provider: AIProviderID = .openCode

    public init() {}

    public func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult {
        let oneYearAgo = now.addingTimeInterval(-366 * 86400)
        let (dbURL, legacyDir) = resolvePaths(customPath: configuration.customDataPath)

        var events: [TokenUsageEvent] = []
        var source: QuotaDataSource = .unavailable

        if FileManager.default.fileExists(atPath: dbURL.path) {
            events = querySQLiteDatabase(at: dbURL, since: oneYearAgo)
            source = .sqliteDB
        }

        if events.isEmpty && FileManager.default.fileExists(atPath: legacyDir.path) {
            events = scanLegacyJSONMessages(in: legacyDir, since: oneYearAgo)
            if !events.isEmpty {
                source = .localLogs
            }
        }

        if !events.isEmpty {
            let est = CollectorHelpers.estimateRemainingFromBudget(
                events: events,
                configuration: configuration,
                now: now
            )
            let latestModel = events.max(by: { $0.timestamp < $1.timestamp })?.model
            let snapshot = CollectorHelpers.applyManualOverrideIfNeeded(
                snapshot: ProviderQuotaSnapshot(
                    provider: provider,
                    remainingFraction: est.remainingFraction,
                    primaryWindowLabel: est.windowLabel,
                    resetsAt: est.resetsAt,
                    source: source,
                    lastUpdated: now,
                    activeModel: latestModel ?? "OpenCode"
                ),
                configuration: configuration
            )
            return CollectorResult(snapshot: snapshot, events: events)
        }

        let emptySnapshot = CollectorHelpers.applyManualOverrideIfNeeded(
            snapshot: ProviderQuotaSnapshot(
                provider: provider,
                remainingFraction: 1.0,
                primaryWindowLabel: "24h",
                source: .unavailable,
                lastUpdated: now,
                statusMessage: "Base opencode.db non détectée"
            ),
            configuration: configuration
        )
        return CollectorResult(snapshot: emptySnapshot, events: [])
    }

    private func resolvePaths(customPath: String) -> (dbURL: URL, legacyDir: URL) {
        let trimmed = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let customURL = CollectorHelpers.expandPath(trimmed)
            if customURL.pathExtension.lowercased() == "db" {
                return (customURL, customURL.deletingLastPathComponent().appendingPathComponent("storage/message"))
            }
            return (customURL.appendingPathComponent("opencode.db"), customURL.appendingPathComponent("storage/message"))
        }

        let env = ProcessInfo.processInfo.environment
        let baseDir: URL
        if let ocData = env["OPENCODE_DATA"], !ocData.isEmpty {
            baseDir = CollectorHelpers.expandPath(ocData)
        } else if let xdgData = env["XDG_DATA_HOME"], !xdgData.isEmpty {
            baseDir = CollectorHelpers.expandPath(xdgData).appendingPathComponent("opencode")
        } else {
            baseDir = CollectorHelpers.homeDirectory.appendingPathComponent(".local/share/opencode")
        }

        return (
            baseDir.appendingPathComponent("opencode.db"),
            baseDir.appendingPathComponent("storage/message")
        )
    }

    /// Lecture sûre en mode `SQLITE_OPEN_READONLY` de la table `message`.
    private func querySQLiteDatabase(at url: URL, since cutoff: Date) -> [TokenUsageEvent] {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }

        sqlite3_busy_timeout(db, 1_500)

        let query = """
        SELECT id, time_created, data
        FROM message
        WHERE json_valid(data) = 1
          AND json_extract(data, '$.tokens') IS NOT NULL
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            // Repli pour les schémas sans colonne `time_created`
            return querySQLiteFallback(db: db, since: cutoff)
        }
        defer { sqlite3_finalize(stmt) }

        var events: [TokenUsageEvent] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? UUID().uuidString
            let timeCreated = sqlite3_column_double(stmt, 1)
            guard let rawJSON = sqlite3_column_text(stmt, 2).map({ String(cString: $0) }),
                  let data = rawJSON.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            if let event = parseMessageDict(dict, id: id, fallbackTimestamp: timeCreated > 0 ? timeCreated : nil, since: cutoff) {
                events.append(event)
            }
        }
        return events
    }

    private func querySQLiteFallback(db: OpaquePointer, since cutoff: Date) -> [TokenUsageEvent] {
        let query = "SELECT id, data FROM message WHERE data LIKE '%tokens%'"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        var events: [TokenUsageEvent] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? UUID().uuidString
            guard let rawJSON = sqlite3_column_text(stmt, 1).map({ String(cString: $0) }),
                  let data = rawJSON.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let event = parseMessageDict(dict, id: id, fallbackTimestamp: nil, since: cutoff) {
                events.append(event)
            }
        }
        return events
    }

    private func scanLegacyJSONMessages(in dir: URL, since cutoff: Date) -> [TokenUsageEvent] {
        let files = CollectorHelpers.enumerateFiles(in: dir, extensions: ["json"], modifiedAfter: cutoff, maxFiles: 2_000)
        var events: [TokenUsageEvent] = []
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let fileDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            if let event = parseMessageDict(
                dict,
                id: file.deletingPathExtension().lastPathComponent,
                fallbackTimestamp: fileDate?.timeIntervalSince1970,
                since: cutoff
            ) {
                events.append(event)
            }
        }
        return events
    }

    private func parseMessageDict(_ dict: [String: Any], id: String, fallbackTimestamp: Double?, since cutoff: Date) -> TokenUsageEvent? {
        guard let tokens = dict["tokens"] as? [String: Any] else { return nil }
        let input = CollectorHelpers.intValue(tokens["input"])
        let output = CollectorHelpers.intValue(tokens["output"])
        let reasoning = CollectorHelpers.intValue(tokens["reasoning"])
        let cache = tokens["cache"] as? [String: Any]
        let cached = CollectorHelpers.intValue(cache?["read"]) + CollectorHelpers.intValue(cache?["write"])

        guard (input + output + reasoning + cached) > 0 else { return nil }

        let timeObj = dict["time"] as? [String: Any]
        let timestamp = CollectorHelpers.parseDate(timeObj?["completed"] ?? timeObj?["created"] ?? dict["createdAt"])
            ?? CollectorHelpers.parseDate(fallbackTimestamp)
            ?? Date()

        guard timestamp >= cutoff else { return nil }

        let modelName: String
        if let m = dict["modelID"] as? String {
            modelName = m
        } else if let mObj = dict["model"] as? [String: Any], let mID = mObj["id"] as? String {
            modelName = mID
        } else if let mStr = dict["model"] as? String {
            modelName = mStr
        } else {
            modelName = "opencode"
        }

        return TokenUsageEvent(
            id: "opencode-\(id)",
            provider: provider,
            timestamp: timestamp,
            model: modelName,
            inputTokens: input,
            outputTokens: output,
            cachedTokens: cached,
            reasoningTokens: reasoning
        )
    }
}
