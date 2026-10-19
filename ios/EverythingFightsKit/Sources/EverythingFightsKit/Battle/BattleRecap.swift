import Foundation

/// The numbers behind the post-battle screen.
public struct BattleRecap: Sendable, Equatable {
    public let damageDealt: [BattleEngine.Side: Int]
    public let biggestHit: (side: BattleEngine.Side, fighter: String, amount: Int)?
    /// The fighter on the winning side that dealt the most damage.
    public let mvp: String?
    public let crits: Int
    public let knockouts: [BattleEngine.Side: Int]

    public static func == (a: BattleRecap, b: BattleRecap) -> Bool {
        a.damageDealt == b.damageDealt && a.mvp == b.mvp && a.crits == b.crits && a.knockouts == b.knockouts
            && a.biggestHit?.amount == b.biggestHit?.amount && a.biggestHit?.fighter == b.biggestHit?.fighter
    }

    public init(_ r: BattleEngine.Result) {
        var dealt: [BattleEngine.Side: Int] = [.left: 0, .right: 0]
        var byFighter: [String: Int] = [:]
        var sideOf: [String: BattleEngine.Side] = [:]
        var best: (BattleEngine.Side, String, Int)?
        var crits = 0
        var kos: [BattleEngine.Side: Int] = [.left: 0, .right: 0]
        for e in r.events {
            switch e.kind {
            case .damage:
                dealt[e.side, default: 0] += e.amount
                byFighter["\(e.side.rawValue):\(e.fighter)", default: 0] += e.amount
                sideOf["\(e.side.rawValue):\(e.fighter)"] = e.side
                if e.crit { crits += 1 }
                if best == nil || e.amount > best!.2 { best = (e.side, e.fighter, e.amount) }
            case .faint:
                // a faint on one side is a knockout for the other
                kos[e.side == .left ? .right : .left, default: 0] += 1
            default: break
            }
        }
        damageDealt = dealt
        biggestHit = best.map { (side: $0.0, fighter: $0.1, amount: $0.2) }
        self.crits = crits
        knockouts = kos
        if let w = r.winner {
            mvp = byFighter.filter { sideOf[$0.key] == w }.max { ($0.value, $1.key) < ($1.value, $0.key) }
                .map { String($0.key.split(separator: ":")[1]) }
        } else {
            mvp = nil
        }
    }
}
