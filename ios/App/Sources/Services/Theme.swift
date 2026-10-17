import SwiftUI
import EverythingFightsKit

extension Color {
    /// "#RRGGBB" -> Color. Falls back to gray for malformed input.
    init(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(), radix: 16) else {
            self = .gray
            return
        }
        self = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum Theme {
    static let background = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let card = Color(red: 0.13, green: 0.13, blue: 0.16)
    static let cardRaised = Color(red: 0.18, green: 0.18, blue: 0.22)
    static let accent = Color(red: 1.0, green: 0.42, blue: 0.21)

    static func tierColor(_ tier: Tier, _ catalog: Catalog) -> Color {
        catalog.info(tier).glow.map { Color(hex: $0) } ?? Color(white: 0.55)
    }

    static func elementSymbol(_ e: Element) -> String {
        switch e {
        case .nature: return "leaf.fill"
        case .water: return "drop.fill"
        case .fire: return "flame.fill"
        case .metal: return "gearshape.fill"
        }
    }

    static func elementColor(_ e: Element) -> Color {
        switch e {
        case .nature: return Color(red: 0.36, green: 0.78, blue: 0.40)
        case .water: return Color(red: 0.30, green: 0.62, blue: 0.98)
        case .fire: return Color(red: 1.0, green: 0.45, blue: 0.25)
        case .metal: return Color(red: 0.70, green: 0.72, blue: 0.78)
        }
    }

    static func archetypeSymbol(_ a: Archetype) -> String {
        switch a {
        case .bruiser: return "figure.boxing"
        case .tank: return "shield.lefthalf.filled"
        case .speedster: return "hare.fill"
        case .trickster: return "wand.and.stars"
        case .support: return "cross.case.fill"
        }
    }
}
