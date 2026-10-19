import Foundation

/// Card frames unlocked by trainer level. Pure looks.
public enum CardFrame: String, Codable, CaseIterable, Sendable {
    case classic, neon, aurora, obsidian, prism

    public var unlockLevel: Int {
        switch self {
        case .classic: return 1
        case .neon: return 3
        case .aurora: return 5
        case .obsidian: return 8
        case .prism: return 12
        }
    }

    public var displayName: String { rawValue.capitalized }

    /// Colors of the frame's border gradient.
    public var colors: [RGB] {
        switch self {
        case .classic: return [RGB(hex: "#3A3A52")!, RGB(hex: "#22222F")!]
        case .neon: return [RGB(hex: "#FF2D87")!, RGB(hex: "#22D3EE")!]
        case .aurora: return [RGB(hex: "#3DDC84")!, RGB(hex: "#7C5CFF")!, RGB(hex: "#22D3EE")!]
        case .obsidian: return [RGB(hex: "#0B0B12")!, RGB(hex: "#5B5B7A")!, RGB(hex: "#0B0B12")!]
        case .prism: return [RGB(hex: "#FF5A36")!, RGB(hex: "#FFD23F")!, RGB(hex: "#3DDC84")!, RGB(hex: "#22D3EE")!, RGB(hex: "#8A5CF6")!]
        }
    }
}
