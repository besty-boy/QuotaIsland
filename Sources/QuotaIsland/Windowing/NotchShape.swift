import SwiftUI

/// Silhouette de Dynamic Island macOS :
/// - En mode encoche (`topFlush == true`) : coins supérieurs concaves épousant la barre de menus / l'encoche,
///   coins inférieurs convexes arrondis.
/// - En mode capsule flottante (`topFlush == false`) : capsule arrondie fluide.
public struct DynamicIslandShape: Shape {
    public var topCornerRadius: CGFloat
    public var bottomCornerRadius: CGFloat
    public var topFlush: Bool

    public init(topCornerRadius: CGFloat = 12, bottomCornerRadius: CGFloat = 20, topFlush: Bool = true) {
        self.topCornerRadius = topCornerRadius
        self.bottomCornerRadius = bottomCornerRadius
        self.topFlush = topFlush
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        guard topFlush else {
            return RoundedRectangle(cornerRadius: bottomCornerRadius, style: .continuous)
                .path(in: rect)
        }

        let topR = min(topCornerRadius, rect.width * 0.15, rect.height * 0.4)
        let botR = min(bottomCornerRadius, (rect.width - 2 * topR) * 0.45, rect.height * 0.6)

        var path = Path()
        // Départ en haut à gauche (bord extérieur de l'oreille concave)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Courbe concave haut-gauche
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR, y: rect.minY + topR),
            control: CGPoint(x: rect.minX + topR, y: rect.minY)
        )

        // Côté gauche descendant
        path.addLine(to: CGPoint(x: rect.minX + topR, y: rect.maxY - botR))

        // Coin convexe bas-gauche
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topR + botR, y: rect.maxY),
            control: CGPoint(x: rect.minX + topR, y: rect.maxY)
        )

        // Bord inférieur
        path.addLine(to: CGPoint(x: rect.maxX - topR - botR, y: rect.maxY))

        // Coin convexe bas-droit
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topR, y: rect.maxY - botR),
            control: CGPoint(x: rect.maxX - topR, y: rect.maxY)
        )

        // Côté droit remontant
        path.addLine(to: CGPoint(x: rect.maxX - topR, y: rect.minY + topR))

        // Courbe concave haut-droite
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - topR, y: rect.minY)
        )

        path.closeSubpath()
        return path
    }
}
