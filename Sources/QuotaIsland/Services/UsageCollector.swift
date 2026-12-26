import Foundation

/// Résultat renvoyé par un collecteur de fournisseur IA.
public struct CollectorResult: Sendable {
    public let snapshot: ProviderQuotaSnapshot
    public let events: [TokenUsageEvent]

    public init(snapshot: ProviderQuotaSnapshot, events: [TokenUsageEvent]) {
        self.snapshot = snapshot
        self.events = events
    }
}

/// Interface commune pour tous les collecteurs de quotas / tokens.
public protocol ProviderCollector: Sendable {
    var provider: AIProviderID { get }
    func collect(configuration: ProviderConfiguration, now: Date) async -> CollectorResult
}

/// Utilitaires communs aux collecteurs (chemins, dates, lancement de CLI, calculs de fenêtre).
enum CollectorHelpers {
    static var homeDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    static func expandPath(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded)
    }

    /// Parse une date ISO-8601 (avec ou sans fractions de secondes) ou un timestamp Unix (secondes ou ms).
    static func parseDate(_ value: Any?) -> Date? {
        if let number = value as? Double {
            if number > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: number / 1000.0)
            } else if number > 1_000_000_000 {
                return Date(timeIntervalSince1970: number)
            }
            return nil
        }
        if let number = value as? Int {
            return parseDate(Double(number))
        }
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if let numeric = Double(trimmed) {
                return parseDate(numeric)
            }
            let isoFractional = ISO8601DateFormatter()
            isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = isoFractional.date(from: trimmed) {
                return date
            }
            let isoBasic = ISO8601DateFormatter()
            isoBasic.formatOptions = [.withInternetDateTime]
            if let date = isoBasic.date(from: trimmed) {
                return date
            }
            let fallback = DateFormatter()
            fallback.locale = Locale(identifier: "en_US_POSIX")
            for fmt in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
                fallback.dateFormat = fmt
                if let date = fallback.date(from: trimmed) {
                    return date
                }
            }
        }
        return nil
    }

    static func intValue(_ value: Any?) -> Int {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let i = Int(s) { return i }
        return 0
    }

    static func doubleValue(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String, let d = Double(s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) {
            return d
        }
        return nil
    }

    /// Trouve un exécutable CLI dans les emplacements classiques macOS + PATH.
    static func findExecutable(named name: String, extraPaths: [String] = []) -> URL? {
        let fm = FileManager.default
        let home = homeDirectory.path
        var candidates: [String] = extraPaths
        candidates += [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.cargo/bin/\(name)",
            "\(home)/.nvm/current/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append("\(dir)/\(name)")
            }
        }
        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    /// Exécute un outil CLI avec un timeout sûr (évite de bloquer l'app).
    static func runProcess(executable: URL, arguments: [String], timeoutSeconds: TimeInterval = 5.0) -> Data? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        var env = ProcessInfo.processInfo.environment
        let extraPath = "\(homeDirectory.path)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = env["PATH"].map { "\($0):\(extraPath)" } ?? extraPath
        process.environment = env

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            semaphore.signal()
        }

        do {
            try process.run()
        } catch {
            return nil
        }

        let waitResult = semaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            process.terminate()
            return nil
        }

        guard process.terminationStatus == 0 else {
            return nil
        }
        return stdoutPipe.fileHandleForReading.readDataToEndOfFile()
    }

    /// Énumère récursivement les fichiers correspondant aux extensions demandées dans un dossier,
    /// en ignorant les fichiers plus anciens que `cutoffDate`.
    static func enumerateFiles(
        in directory: URL,
        extensions: Set<String>,
        modifiedAfter cutoffDate: Date? = nil,
        maxFiles: Int = 2_000
    ) -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }

        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [(URL, Date)] = []
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard extensions.contains(ext) else { continue }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            let modDate = values.contentModificationDate ?? .distantPast
            if let cutoffDate, modDate < cutoffDate { continue }
            results.append((fileURL, modDate))
        }

        results.sort { $0.1 > $1.1 }
        return Array(results.prefix(maxFiles).map(\.0))
    }

    /// Calcule un quota restant estimé à partir de la consommation de tokens sur la fenêtre glissante configurée.
    static func estimateRemainingFromBudget(
        events: [TokenUsageEvent],
        configuration: ProviderConfiguration,
        now: Date
    ) -> (remainingFraction: Double, resetsAt: Date?, windowLabel: String) {
        let windowHours = max(1, configuration.resetWindowHours)
        let budget = max(10_000, configuration.windowTokenBudget)
        let windowStart = now.addingTimeInterval(-Double(windowHours) * 3600.0)
        let windowEvents = events.filter { $0.timestamp >= windowStart }
        let used = windowEvents.reduce(0) { $0 + $1.totalTokens }
        let remaining = max(0.0, min(1.0, 1.0 - Double(used) / Double(budget)))

        let resetsAt: Date? = windowEvents
            .map(\.timestamp)
            .min()
            .map { $0.addingTimeInterval(Double(windowHours) * 3600.0) }

        let label: String
        if windowHours >= 24 * 28 {
            label = "Mensuel"
        } else if windowHours >= 24 * 7 {
            label = "7j"
        } else if windowHours >= 24 {
            label = "\(windowHours / 24)j"
        } else {
            label = "\(windowHours)h"
        }

        return (remaining, resetsAt, label)
    }

    /// Applique une surcharge manuelle si configurée par l'utilisateur.
    static func applyManualOverrideIfNeeded(
        snapshot: ProviderQuotaSnapshot,
        configuration: ProviderConfiguration
    ) -> ProviderQuotaSnapshot {
        guard let manual = configuration.manualRemainingPercent else {
            return snapshot
        }
        let clamped = Double(min(100, max(0, manual))) / 100.0
        return ProviderQuotaSnapshot(
            provider: snapshot.provider,
            remainingFraction: clamped,
            primaryWindowLabel: "Manuel",
            resetsAt: snapshot.resetsAt,
            secondaryWindows: snapshot.secondaryWindows,
            source: .manualBudget,
            lastUpdated: snapshot.lastUpdated,
            activeModel: snapshot.activeModel,
            statusMessage: "Quota défini manuellement"
        )
    }
}
