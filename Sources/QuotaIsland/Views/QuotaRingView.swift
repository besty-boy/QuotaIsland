import SwiftUI

/// Logo d'un fournisseur entouré d'un anneau circulaire de quota :
/// - L'anneau est à 100% (cercle complet) quand le quota est plein (`remainingFraction == 1.0`).
/// - Il diminue progressivement au fur et à mesure que le quota est consommé.
public struct QuotaRingLogoView: View {
    public let provider: AIProviderID
    /// Fraction restante entre 0.0 (vide) et 1.0 (plein à 100%).
    public let remainingFraction: Double
    public let diameter: CGFloat
    public let lineWidth: CGFloat
    public let showCenterBackground: Bool

    public init(
        provider: AIProviderID,
        remainingFraction: Double,
        diameter: CGFloat = 34,
        lineWidth: CGFloat = 3.0,
        showCenterBackground: Bool = true
    ) {
        self.provider = provider
        self.remainingFraction = min(1.0, max(0.0, remainingFraction))
        self.diameter = diameter
        self.lineWidth = lineWidth
        self.showCenterBackground = showCenterBackground
    }

    private var ringColors: [Color] {
        if remainingFraction <= 0.15 {
            return [Color(red: 1.0, green: 0.27, blue: 0.28), Color(red: 0.96, green: 0.42, blue: 0.24)]
        } else if remainingFraction <= 0.30 {
            return [Color(red: 1.0, green: 0.72, blue: 0.16), Color(red: 0.98, green: 0.48, blue: 0.14)]
        } else {
            return provider.gradientColors
        }
    }

    public var body: some View {
        ZStack {
            if showCenterBackground {
                Circle()
                    .fill(Color.white.opacity(0.07))
                    .frame(width: diameter - lineWidth * 1.4, height: diameter - lineWidth * 1.4)
            }

            // Piste d'arrière-plan (part consommée)
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: lineWidth)

            // Anneau actif (100% plein -> diminue au fil du quota restant)
            Circle()
                .trim(from: 0, to: remainingFraction)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: ringColors + [ringColors.first ?? .white]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: (ringColors.first ?? .clear).opacity(0.45), radius: diameter > 30 ? 4 : 2)
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: remainingFraction)

            // Logo vectoriel centré
            ProviderLogoView(provider: provider, size: diameter * 0.48)
        }
        .frame(width: diameter, height: diameter)
    }
}
