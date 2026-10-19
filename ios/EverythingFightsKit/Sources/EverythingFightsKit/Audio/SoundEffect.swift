import Foundation

/// Every sound in the game. All made from math at launch: no audio files, nothing to license.
public enum SoundEffect: String, CaseIterable, Sendable, Codable {
    case tap, toggle
    case revealCharge, revealCommon, revealUncommon, revealRare, revealEpic, revealLegendary
    case hit, crit, dodge, heal, shield, burn, stun, faint
    case victory, defeat
    case coin, levelUp, questDone, error

    public static func reveal(_ tier: Tier) -> SoundEffect {
        switch tier {
        case .common: return .revealCommon
        case .uncommon: return .revealUncommon
        case .rare: return .revealRare
        case .epic: return .revealEpic
        case .legendary: return .revealLegendary
        }
    }

    /// The sound for a battle event, if it has one.
    public static func forBattle(_ e: BattleEngine.Event) -> SoundEffect? {
        switch e.kind {
        case .damage: return e.crit ? .crit : .hit
        case .dodge: return .dodge
        case .heal: return .heal
        case .shield: return .shield
        case .burnTick: return .burn
        case .stunned: return .stun
        case .faint: return .faint
        default: return nil
        }
    }
}
