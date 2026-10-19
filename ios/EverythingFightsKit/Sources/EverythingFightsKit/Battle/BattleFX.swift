import Foundation

/// How each battle moment looks: shape, color, how many particles, how long, and where.
/// Every move looks different so you can follow a fight without reading the log.
public struct BattleFX: Sendable, Equatable {
    public enum Shape: String, Sendable, CaseIterable {
        case slash        // diagonal streaks across the target
        case impact       // ring + shards bursting from the target
        case embers       // rising sparks (burn)
        case bubble       // a dome over the caster (shield)
        case leaves       // soft rising motes (heal)
        case bolts        // jagged sparks circling the head (stun)
        case beam         // a stream from target back to the caster (drain)
        case aura         // a pulsing ring around the caster (focus)
        case downArrows   // falling chevrons (weaken)
        case dust         // a collapse puff (faint)
        case whoosh       // a sideways blur (dodge)
    }

    public enum Anchor: String, Sendable { case actor, target }

    public let shape: Shape
    public let color: RGB
    public let count: Int
    public let duration: Double
    public let anchor: Anchor

    public init(shape: Shape, color: RGB, count: Int, duration: Double, anchor: Anchor) {
        self.shape = shape
        self.color = color
        self.count = count
        self.duration = duration
        self.anchor = anchor
    }

    /// The effect for one event, or nil if it's text only. Attacks take the attacker's element color.
    public static func effect(for e: BattleEngine.Event, actorElement: Element) -> BattleFX? {
        let element = ElementStyle.gradient(actorElement).0
        switch e.kind {
        case .damage:
            let heavy = e.ability == .heavyHit || e.crit
            let shape: Shape = e.ability == .doubleTap || e.ability == .strike ? .slash : .impact
            return BattleFX(shape: shape, color: e.crit ? RGB(hex: "#FFD23F")! : element,
                            count: heavy ? 22 : 12, duration: heavy ? 0.55 : 0.4, anchor: .target)
        case .burnTick: return BattleFX(shape: .embers, color: RGB(hex: "#FF7A2F")!, count: 14, duration: 0.7, anchor: .actor)
        case .shield: return BattleFX(shape: .bubble, color: RGB(hex: "#7CC8FF")!, count: 1, duration: 0.9, anchor: .actor)
        case .heal:
            return e.ability == .drain
                ? BattleFX(shape: .beam, color: RGB(hex: "#C86BFF")!, count: 10, duration: 0.6, anchor: .actor)
                : BattleFX(shape: .leaves, color: RGB(hex: "#7EE08A")!, count: 14, duration: 0.8, anchor: .actor)
        case .stunned: return BattleFX(shape: .bolts, color: RGB(hex: "#FFE14D")!, count: 6, duration: 0.8, anchor: .actor)
        case .focus: return BattleFX(shape: .aura, color: RGB(hex: "#FF5A36")!, count: 1, duration: 0.8, anchor: .actor)
        case .weaken: return BattleFX(shape: .downArrows, color: RGB(hex: "#B28CFF")!, count: 5, duration: 0.8, anchor: .actor)
        case .faint: return BattleFX(shape: .dust, color: RGB(hex: "#A9A8BE")!, count: 18, duration: 0.8, anchor: .actor)
        case .dodge: return BattleFX(shape: .whoosh, color: RGB(hex: "#F4F3FA")!, count: 5, duration: 0.35, anchor: .actor)
        case .enter, .move, .skipped, .missedStun: return nil
        }
    }

    /// Backdrop lighting per element, so fights don't all look the same.
    public static func arena(for e: Element) -> (top: RGB, bottom: RGB, glow: RGB) {
        let (light, deep) = ElementStyle.gradient(e)
        return (deep.darker(0.72), Style.ink, light)
    }
}
