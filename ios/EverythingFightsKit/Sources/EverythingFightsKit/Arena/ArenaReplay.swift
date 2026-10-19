import Foundation

/// Rebuilds a server fight on the phone from its seed. Both engines replay the same golden battles
/// in tests, so the fingerprints should always match. If one doesn't, we say so instead of
/// pretending.
public enum ArenaReplay {
    public struct Replay: Sendable {
        /// Attacker on the left, defender on the right, same as the server.
        public let result: BattleEngine.Result
        public let attacker: [FighterTemplate]
        public let defender: [FighterTemplate]
        public let verified: Bool

        /// Your team on the left, whichever side you were on.
        public func perspective(isDefense: Bool) -> (mine: [FighterTemplate], foes: [FighterTemplate], result: BattleEngine.Result) {
            isDefense ? (defender, attacker, result.mirrored()) : (attacker, defender, result)
        }
    }

    public static func replay(_ fight: ArenaFight, catalog: Catalog) -> Replay? {
        guard let seed = UInt64(fight.seed) else { return nil }
        let a = fight.attackerTeam.compactMap { catalog.type($0) }.map { FighterTemplate(type: $0, catalog: catalog) }
        let d = fight.defenderTeam.compactMap { catalog.type($0) }.map { FighterTemplate(type: $0, catalog: catalog) }
        guard a.count == fight.attackerTeam.count, d.count == fight.defenderTeam.count, (1...3).contains(a.count), (1...3).contains(d.count)
        else { return nil }
        let r = BattleEngine(catalog: catalog).fight(left: a, right: d, seed: seed)
        return Replay(result: r, attacker: a, defender: d, verified: r.eventsHash == fight.eventsHash && r.rounds == fight.rounds)
    }

    /// A fresh idempotency key for one fight attempt.
    public static func newKey() -> String { "arena-\(UUID().uuidString.lowercased())" }
}

extension BattleEngine.Result {
    /// The same battle with the sides swapped.
    public func mirrored() -> BattleEngine.Result {
        func flip(_ s: BattleEngine.Side) -> BattleEngine.Side { s == .left ? .right : .left }
        return BattleEngine.Result(
            winner: winner.map(flip), rounds: rounds,
            events: events.map { .init(round: $0.round, side: flip($0.side), fighter: $0.fighter, kind: $0.kind, ability: $0.ability,
                                       amount: $0.amount, crit: $0.crit, targetHP: $0.targetHP) },
            leftRemaining: rightRemaining, rightRemaining: leftRemaining)
    }
}
