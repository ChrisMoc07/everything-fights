import Foundation

/// One moment of battle playback: when it plays, how hard the screen shakes, what number
/// floats up, what the phone feels. Worked out here so it's tested; the app just draws it.
public struct BattleBeat: Sendable, Equatable {
    public enum Float: Sendable, Equatable {
        case damage(Int, crit: Bool)
        case heal(Int)
        case burn(Int)
        case dodge
        case status(String)
    }

    public let event: BattleEngine.Event
    /// Seconds from the start of playback.
    public let at: Double
    /// Screen shake amplitude in points (0 = none).
    public let shake: Double
    /// Freeze on impact, in seconds.
    public let hitStop: Double
    public let flash: Bool
    public let float: Float?
    /// Which side the floating text and flash belong to.
    public let floatSide: BattleEngine.Side?
    public let haptic: HapticBeat?
    /// 0...1, how big this moment is.
    public let strength: Double
}

public struct JuiceSettings: Sendable, Equatable {
    public var speed: Double = 1
    public var reduceMotion = false
    public var haptics = true

    public init(speed: Double = 1, reduceMotion: Bool = false, haptics: Bool = true) {
        self.speed = speed
        self.reduceMotion = reduceMotion
        self.haptics = haptics
    }
}

public enum Juice {
    public static let minShake = 2.0
    public static let maxShake = 10.0
    public static let flashDuration = 0.08
    /// A hit worth this share of the target's max HP counts as full strength.
    public static let fullStrengthShare = 0.25
    /// After this many hits in a row, haptics drop to half strength.
    public static let fatigueAfter = 10
    /// Haptics never fire closer together than this (at most 5 per second).
    public static let minHapticGap = 0.2

    static func pause(_ k: BattleEngine.Event.Kind) -> Double {
        switch k {
        case .enter: return 0.7
        case .move: return 0.45
        case .damage: return 0.3
        case .faint: return 0.8
        case .dodge, .heal, .shield, .stunned, .missedStun, .burnTick, .focus, .weaken: return 0.35
        case .skipped: return 0.5
        }
    }

    public static func beats(for result: BattleEngine.Result, catalog: Catalog, settings: JuiceSettings = .init()) -> [BattleBeat] {
        var out: [BattleBeat] = []
        var clock = 0.0
        var streak = 0
        var lastHaptic = -Double.infinity

        func maxHP(_ id: String) -> Int { catalog.type(id).map { catalog.stats(for: $0.archetype).hp } ?? 300 }
        func other(_ s: BattleEngine.Side) -> BattleEngine.Side { s == .left ? .right : .left }

        // the fighter on each side right now, to size hits against the target's max HP
        var current: [BattleEngine.Side: String] = [:]

        for e in result.events {
            var shake = 0.0, stop = 0.0, flash = false, strength = 0.0
            var float: BattleBeat.Float?
            var side: BattleEngine.Side?
            var haptic: HapticBeat?

            switch e.kind {
            case .enter:
                current[e.side] = e.fighter
                streak = 0
                strength = 0.3
                haptic = HapticBeat(time: 0, intensity: 0.35, sharpness: 0.2)
            case .damage:
                let target = current[other(e.side)] ?? e.fighter
                let share = Double(e.amount) / Double(maxHP(target))
                strength = min(1, share / fullStrengthShare)
                if e.crit { strength = min(1, strength + 0.25) }
                shake = minShake + (maxShake - minShake) * strength
                stop = 0.06 + 0.03 * strength
                flash = e.crit || strength >= 0.5
                float = .damage(e.amount, crit: e.crit)
                side = other(e.side)
                streak += 1
                let fatigue = streak > fatigueAfter ? 0.5 : 1
                haptic = HapticBeat(time: 0, intensity: (0.3 + 0.4 * strength) * fatigue, sharpness: e.crit ? 0.8 : 0.5)
            case .burnTick:
                strength = 0.2
                float = .burn(e.amount)
                side = e.side
                shake = minShake
            case .heal:
                strength = 0.3
                float = .heal(e.amount)
                side = e.side
                haptic = HapticBeat(time: 0, intensity: 0.3, sharpness: 0.1)
            case .dodge:
                strength = 0.2
                float = .dodge
                side = e.side
            case .faint:
                strength = 1
                shake = maxShake * 0.6
                flash = true
                side = e.side
                streak = 0
                haptic = HapticBeat(time: 0, intensity: 0.9, sharpness: 0.3, duration: 0.18)
            case .stunned:
                strength = 0.5
                float = .status("STUNNED")
                side = e.side
                shake = minShake
                haptic = HapticBeat(time: 0, intensity: 0.5, sharpness: 0.9)
            case .missedStun: float = .status("RESISTED"); side = e.side
            case .shield: strength = 0.3; float = .status("SHIELD"); side = e.side
            case .focus: strength = 0.3; float = .status("FOCUSED"); side = e.side
            case .weaken: strength = 0.3; float = .status("WEAKENED"); side = e.side
            case .skipped: float = .status("STUNNED"); side = e.side
            case .move: strength = 0.1
            }

            if settings.reduceMotion { shake = 0; stop = 0; flash = false }
            if !settings.haptics { haptic = nil }
            if haptic != nil {
                if clock - lastHaptic < minHapticGap { haptic = nil } else { lastHaptic = clock }
            }
            out.append(BattleBeat(event: e, at: clock, shake: shake, hitStop: stop, flash: flash, float: float,
                                  floatSide: side, haptic: haptic, strength: strength))
            clock += (pause(e.kind) + stop) / max(settings.speed, 0.1)
        }
        return out
    }

    /// Total playback length in seconds.
    public static func duration(_ beats: [BattleBeat], settings: JuiceSettings = .init()) -> Double {
        guard let last = beats.last else { return 0 }
        return last.at + (pause(last.event.kind) + last.hitStop) / max(settings.speed, 0.1)
    }
}
