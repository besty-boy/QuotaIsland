import SwiftUI

/// Logos vectoriels natifs SwiftUI pour chaque abonnement IA (nets sur Retina, zéro dépendance externe).
public struct ProviderLogoView: View {
    public let provider: AIProviderID
    public let size: CGFloat

    public init(provider: AIProviderID, size: CGFloat = 18) {
        self.provider = provider
        self.size = size
    }

    public var body: some View {
        Group {
            switch provider {
            case .geminiAGY:
                geminiLogo
            case .mistralVibe:
                mistralLogo
            case .codex:
                codexLogo
            case .openCode:
                openCodeLogo
            case .claudeCode:
                claudeLogo
            case .cursor:
                cursorLogo
            case .copilot:
                copilotLogo
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(provider.displayName)
    }

    // MARK: - Gemini (AGY) : Étoile 4 branches brillante

    private var geminiLogo: some View {
        ZStack {
            GeminiSparkShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.30, green: 0.62, blue: 1.0),
                            Color(red: 0.62, green: 0.44, blue: 1.0),
                            Color(red: 0.32, green: 0.85, blue: 0.98)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            // Petite étincelle satellite AGY en haut à droite
            GeminiSparkShape()
                .fill(Color.white.opacity(0.92))
                .frame(width: size * 0.28, height: size * 0.28)
                .offset(x: size * 0.30, y: -size * 0.30)
        }
    }

    // MARK: - Mistral Vibe : "M" pixelisé en bandes chaudes dégradées

    private var mistralLogo: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let cols = 7
            let rows = 5
            let cellW = w / CGFloat(cols)
            let cellH = h / CGFloat(rows)

            let rowColors: [Color] = [
                Color(red: 1.00, green: 0.84, blue: 0.16),
                Color(red: 1.00, green: 0.66, blue: 0.12),
                Color(red: 0.99, green: 0.48, blue: 0.12),
                Color(red: 0.94, green: 0.31, blue: 0.12),
                Color(red: 0.86, green: 0.19, blue: 0.14)
            ]

            // Matrice 5x7 du "M" Mistral
            let pattern: [[Int]] = [
                [1, 1, 0, 0, 0, 1, 1],
                [1, 1, 1, 0, 1, 1, 1],
                [1, 1, 1, 1, 1, 1, 1],
                [1, 1, 0, 1, 0, 1, 1],
                [1, 1, 0, 0, 0, 1, 1]
            ]

            let inset = max(0.3, w * 0.015)
            for r in 0..<rows {
                for c in 0..<cols where pattern[r][c] == 1 {
                    let rect = CGRect(
                        x: CGFloat(c) * cellW + inset,
                        y: CGFloat(r) * cellH + inset,
                        width: cellW - inset * 2,
                        height: cellH - inset * 2
                    )
                    let rounded = Path(roundedRect: rect, cornerRadius: max(0.5, cellW * 0.18))
                    context.fill(rounded, with: .color(rowColors[r]))
                }
            }
        }
        .padding(size * 0.08)
    }

    // MARK: - Codex (OpenAI) : Hexagone + nœud orbital géométrique

    private var codexLogo: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let radius = min(canvasSize.width, canvasSize.height) * 0.38
            let strokeWidth = max(1.3, size * 0.105)
            let gradient = Gradient(colors: [
                Color(red: 0.14, green: 0.86, blue: 0.64),
                Color(red: 0.10, green: 0.66, blue: 0.78)
            ])
            let shading = GraphicsContext.Shading.linearGradient(
                gradient,
                startPoint: .zero,
                endPoint: CGPoint(x: canvasSize.width, y: canvasSize.height)
            )

            // 6 pétales entrelacés évoquant la rosace OpenAI / Codex
            for i in 0..<6 {
                let angle = Double(i) * (.pi / 3.0) - .pi / 6.0
                let offset = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * radius * 0.42,
                    y: center.y + CGFloat(sin(angle)) * radius * 0.42
                )
                let loopRect = CGRect(
                    x: offset.x - radius * 0.48,
                    y: offset.y - radius * 0.48,
                    width: radius * 0.96,
                    height: radius * 0.96
                )
                let path = Path(ellipseIn: loopRect)
                context.stroke(path, with: shading, lineWidth: strokeWidth * 0.82)
            }
        }
    }

    // MARK: - OpenCode : Cadre carré + chevron terminal `>_`

    private var openCodeLogo: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let stroke = max(1.4, size * 0.115)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [
                    Color(red: 0.56, green: 0.52, blue: 1.0),
                    Color(red: 0.24, green: 0.82, blue: 0.98)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: w, y: h)
            )

            let box = CGRect(x: stroke, y: stroke, width: w - stroke * 2, height: h - stroke * 2)
            context.stroke(
                Path(roundedRect: box, cornerRadius: w * 0.24),
                with: shading,
                lineWidth: stroke
            )

            // Chevron ">"
            var chevron = Path()
            chevron.move(to: CGPoint(x: w * 0.30, y: h * 0.36))
            chevron.addLine(to: CGPoint(x: w * 0.48, y: h * 0.50))
            chevron.addLine(to: CGPoint(x: w * 0.30, y: h * 0.64))
            context.stroke(chevron, with: .color(.white), style: StrokeStyle(lineWidth: stroke * 0.95, lineCap: .round, lineJoin: .round))

            // Trait "_"
            var underscore = Path()
            underscore.move(to: CGPoint(x: w * 0.54, y: h * 0.64))
            underscore.addLine(to: CGPoint(x: w * 0.72, y: h * 0.64))
            context.stroke(underscore, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: stroke * 0.95, lineCap: .round))
        }
    }

    // MARK: - Claude Code : Soleil / Starburst géométrique terracotta

    private var claudeLogo: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let rOuter = min(canvasSize.width, canvasSize.height) * 0.45
            let stroke = max(1.5, size * 0.125)
            let color = Color(red: 0.91, green: 0.52, blue: 0.35)

            for i in 0..<8 {
                let angle = Double(i) * (.pi / 4.0)
                let start = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * rOuter * 0.22,
                    y: center.y + CGFloat(sin(angle)) * rOuter * 0.22
                )
                let end = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * rOuter,
                    y: center.y + CGFloat(sin(angle)) * rOuter
                )
                var ray = Path()
                ray.move(to: start)
                ray.addLine(to: end)
                context.stroke(ray, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
            }
        }
    }

    // MARK: - Cursor : Prisme / flèche isométrique

    private var cursorLogo: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            var arrow = Path()
            arrow.move(to: CGPoint(x: w * 0.20, y: h * 0.14))
            arrow.addLine(to: CGPoint(x: w * 0.86, y: h * 0.48))
            arrow.addLine(to: CGPoint(x: w * 0.54, y: h * 0.57))
            arrow.addLine(to: CGPoint(x: w * 0.42, y: h * 0.88))
            arrow.closeSubpath()

            context.fill(
                arrow,
                with: .linearGradient(
                    Gradient(colors: [Color.white, Color(red: 0.56, green: 0.72, blue: 1.0)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: w, y: h)
                )
            )
        }
    }

    // MARK: - GitHub Copilot : Visière futuriste

    private var copilotLogo: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let stroke = max(1.3, size * 0.10)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [
                    Color(red: 0.68, green: 0.45, blue: 1.0),
                    Color(red: 0.34, green: 0.62, blue: 1.0)
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: w, y: h)
            )

            let visor = CGRect(x: w * 0.12, y: h * 0.28, width: w * 0.76, height: h * 0.46)
            context.stroke(Path(roundedRect: visor, cornerRadius: h * 0.22), with: shading, lineWidth: stroke)

            let leftEye = CGRect(x: w * 0.31, y: h * 0.43, width: w * 0.12, height: h * 0.18)
            let rightEye = CGRect(x: w * 0.57, y: h * 0.43, width: w * 0.12, height: h * 0.18)
            context.fill(Path(roundedRect: leftEye, cornerRadius: w * 0.05), with: .color(.white))
            context.fill(Path(roundedRect: rightEye, cornerRadius: w * 0.05), with: .color(.white))
        }
    }
}

/// Forme d'étoile à 4 branches (Gemini).
private struct GeminiSparkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let midX = rect.midX
        let midY = rect.midY
        var path = Path()
        path.move(to: CGPoint(x: midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: midY), control: CGPoint(x: midX, y: midY))
        path.addQuadCurve(to: CGPoint(x: midX, y: rect.maxY), control: CGPoint(x: midX, y: midY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: midY), control: CGPoint(x: midX, y: midY))
        path.addQuadCurve(to: CGPoint(x: midX, y: rect.minY), control: CGPoint(x: midX, y: midY))
        path.closeSubpath()
        return path
    }
}
