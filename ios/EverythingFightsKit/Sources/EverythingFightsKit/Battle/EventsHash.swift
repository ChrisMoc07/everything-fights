import Foundation

extension BattleEngine {
    /// Fingerprint of a fight. The server makes the same one, so the phone can check its replay.
    public static func eventsHash(_ events: [Event]) -> String {
        let s = events.map { e in
            "\(e.round)|\(e.side.rawValue)|\(e.fighter)|\(e.kind.rawValue)|\(e.ability?.rawValue ?? "")|\(e.amount)|\(e.crit ? 1 : 0)|\(e.targetHP ?? 0)"
        }.joined(separator: "\n")
        let hex = String(SeededRandom.fnv1a(s), radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}

extension BattleEngine.Result {
    public var eventsHash: String { BattleEngine.eventsHash(events) }
}
