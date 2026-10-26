import Foundation

/// How much show a moment gets. Rare finds earn the full ceremony; commons stay quick.
public enum Ceremony: Int, Sendable, Comparable, Codable {
    case quick, standard, full
    public static func < (a: Ceremony, b: Ceremony) -> Bool { a.rawValue < b.rawValue }
}

/// One beat of a haptic pattern: a tap at `time` seconds (or a buzz, when `duration` > 0).
public struct HapticBeat: Sendable, Equatable, Codable {
    public let time: Double
    public let intensity: Double
    public let sharpness: Double
    public let duration: Double

    public init(time: Double, intensity: Double, sharpness: Double, duration: Double = 0) {
        self.time = time
        self.intensity = intensity
        self.sharpness = sharpness
        self.duration = duration
    }
}

/// Everything about how a rarity tier looks, moves and feels.
public struct TierStyle: Sendable, Equatable {
    public let tier: Tier
    public let color: RGB
    /// Underglow blur radius in points; 0 means no glow.
    public let glowRadius: Double
    public let glowOpacity: Double
    /// Seconds per breath of the underglow. Rarer breathes faster.
    public let breathPeriod: Double
    /// 0 = plain card, 1 = full rainbow foil.
    public let foil: Double
    public let particles: Int
    /// Seconds the reveal holds on the color before showing the card.
    public let charge: Double
    public let ceremony: Ceremony
    public let haptic: [HapticBeat]
}

public enum ElementStyle {
    /// Two colors for an element's gradient (light, deep).
    public static func gradient(_ e: Element) -> (RGB, RGB) {
        switch e {
        case .nature: return (RGB(hex: "#7EE08A")!, RGB(hex: "#1F7A4D")!)
        case .water: return (RGB(hex: "#7CC8FF")!, RGB(hex: "#1D4FB8")!)
        case .fire: return (RGB(hex: "#FFB066")!, RGB(hex: "#D23A1E")!)
        case .metal: return (RGB(hex: "#E3E7EE")!, RGB(hex: "#5B6475")!)
        }
    }

    public static func symbol(_ e: Element) -> String {
        switch e {
        case .nature: return "leaf.fill"
        case .water: return "drop.fill"
        case .fire: return "flame.fill"
        case .metal: return "gearshape.fill"
        }
    }
}

/// The design system. Every color and timing in the app comes from here, and tests hold
/// them to docs/design.md.
public enum Style {
    // Backgrounds, darkest to lightest. Near-black with a hint of violet.
    public static let ink = RGB(hex: "#07070C")!
    public static let surface = RGB(hex: "#101019")!
    public static let surfaceRaised = RGB(hex: "#181826")!
    public static let stroke = RGB(hex: "#2A2A3D")!

    public static let textPrimary = RGB(hex: "#F4F3FA")!
    public static let textSecondary = RGB(hex: "#A9A8BE")!
    /// Brand accent: hot coral.
    public static let accent = RGB(hex: "#FF5A36")!
    public static let accentAlt = RGB(hex: "#FF2D87")!

    public static let positive = RGB(hex: "#3DDC84")!
    public static let negative = RGB(hex: "#FF4D5E")!
    public static let commonColor = RGB(hex: "#9AA0AE")!

    public static let backgrounds = [ink, surface, surfaceRaised]

    // Motion
    public static let pressScale = 0.94
    public static let springResponse = 0.35
    public static let springBounce = 0.3
    public static let maxTiltDegrees = 12.0
    /// How far (points) a card's photo slides against its frame at full tilt.
    public static let parallaxDepth = 7.0

    public static func color(_ tier: Tier, catalog: Catalog) -> RGB {
        RGB(hex: catalog.info(tier).glow) ?? commonColor
    }

    public static func tier(_ tier: Tier, catalog: Catalog) -> TierStyle {
        let o = Double(tier.order)                // 0...4
        let glows = catalog.info(tier).glow != nil
        return TierStyle(
            tier: tier,
            color: color(tier, catalog: catalog),
            glowRadius: glows ? 8 + o * 5 : 0,      // 13, 18, 23, 28
            glowOpacity: glows ? 0.45 + o * 0.1 : 0,
            breathPeriod: 3.2 - o * 0.4,          // 3.2 ... 1.6
            foil: o / 4,
            particles: [12, 24, 40, 60, 90][tier.order],
            charge: [0.5, 0.8, 1.2, 1.7, 2.2][tier.order],
            ceremony: tier >= .epic ? .full : (tier >= .uncommon ? .standard : .quick),
            haptic: hapticPattern(tier)
        )
    }

    /// Reveal haptic: a heartbeat that speeds up during the charge, then one hit sized to the tier.
    static func hapticPattern(_ tier: Tier) -> [HapticBeat] {
        let o = Double(tier.order)
        let beats = tier.order + 1
        let charge = [0.5, 0.8, 1.2, 1.7, 2.2][tier.order]
        var out: [HapticBeat] = []
        for i in 0..<beats {
            let t = charge * Double(i) / Double(beats)
            out.append(HapticBeat(time: t, intensity: 0.25 + 0.3 * Double(i) / Double(max(beats - 1, 1)), sharpness: 0.3))
        }
        out.append(HapticBeat(time: charge, intensity: min(1, 0.55 + o * 0.12), sharpness: 0.5 + o * 0.1))
        if tier >= .epic { out.append(HapticBeat(time: charge + 0.05, intensity: 0.5, sharpness: 0.2, duration: 0.35)) }
        return out
    }
}
