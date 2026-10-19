import SwiftUI
import EverythingFightsKit

/// Shakes a view horizontally. Animate `amount` from 0 to N to shake N times.
struct Shake: GeometryEffect {
    var amplitude: CGFloat
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = amplitude * sin(amount * .pi * 2)
        let y = amplitude * 0.35 * sin(amount * .pi * 3)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: y))
    }
}
