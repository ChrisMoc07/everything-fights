import XCTest
@testable import EverythingFightsKit

final class BattleTests: XCTestCase {
    var catalog: Catalog!
    var engine: BattleEngine!
    override func setUpWithError() throws {
        catalog = try Catalog.bundled()
        engine = BattleEngine(catalog: catalog)
    }
    func f(_ id: String) -> FighterTemplate { FighterTemplate(type: catalog.type(id)!, catalog: catalog) }

    func testSameSeedSameBattle() {
        let a = engine.fight(left: [f("cactus")], right: [f("guitar")], seed: 42)
        let b = engine.fight(left: [f("cactus")], right: [f("guitar")], seed: 42)
        XCTAssertEqual(a, b)
        let c = engine.fight(left: [f("cactus")], right: [f("guitar")], seed: 43)
        XCTAssertNotEqual(a.events, c.events)
    }

    func testBattlesEndAndHealthStaysInRange() {
        for (i, x) in catalog.types.enumerated() {
            for y in catalog.types.prefix(10) {
                let r = engine.fight(left: [f(x.id)], right: [f(y.id)], seed: UInt64(i))
                XCTAssertLessThanOrEqual(r.rounds, engine.maxRounds)
                for e in r.events {
                    if let hp = e.targetHP { XCTAssertGreaterThanOrEqual(hp, 0) }
                    XCTAssertGreaterThanOrEqual(e.amount, 0)
                }
                if r.rounds < engine.maxRounds, r.winner == .left { XCTAssertEqual(r.rightRemaining, 0, "a knockout win means the loser has nobody left") }
            }
        }
    }

    func testThreeVersusThree() {
        let r = engine.fight(left: [f("mug"), f("cat"), f("guitar")], right: [f("pebble"), f("dog"), f("tortoise")], seed: 7)
        XCTAssertNotNil(r.winner)
        XCTAssertEqual(r.events.filter { $0.kind == .enter }.count >= 2, true)
    }

    /// Rarity must not decide fights: every type wins between 35% and 65% of its matches against
    /// the whole catalog (both sides, many seeds).
    func testNoTypeDominatesOrIsHopeless() {
        var wins: [String: Double] = [:], games: [String: Double] = [:]
        let seeds = 12
        for x in catalog.types {
            for y in catalog.types where y.id != x.id {
                for s in 0..<seeds {
                    let r = engine.fight(left: [f(x.id)], right: [f(y.id)], seed: UInt64(s * 7919 + x.id.count))
                    games[x.id, default: 0] += 1
                    games[y.id, default: 0] += 1
                    switch r.winner {
                    case .left: wins[x.id, default: 0] += 1
                    case .right: wins[y.id, default: 0] += 1
                    case nil: wins[x.id, default: 0] += 0.5; wins[y.id, default: 0] += 0.5
                    }
                }
            }
        }
        var report: [(String, Double)] = []
        for t in catalog.types { report.append((t.id, (wins[t.id] ?? 0) / games[t.id]!)) }
        report.sort { $0.1 > $1.1 }
        print("win rates:", report.map { "\($0.0)=\(String(format: "%.2f", $0.1))" }.joined(separator: " "))
        for (id, rate) in report {
            XCTAssertGreaterThanOrEqual(rate, 0.35, "\(id) is too weak")
            XCTAssertLessThanOrEqual(rate, 0.65, "\(id) is too strong")
        }
        // and rarity doesn't buy power on average
        let byTier = Dictionary(grouping: report, by: { catalog.type($0.0)!.tier }).mapValues { $0.map(\.1).reduce(0, +) / Double($0.count) }
        for (tier, rate) in byTier { XCTAssertEqual(rate, 0.5, accuracy: 0.12, "\(tier) average") }
    }

    func testElementAdvantageHelps() {
        // same archetype, different element: tortoise (water tank) vs pebble (nature tank); nature beats water
        var natureWins = 0
        for s in 0..<200 {
            if engine.fight(left: [f("pebble")], right: [f("mug")], seed: UInt64(s)).winner == .left { natureWins += 1 }
        }
        XCTAssertGreaterThan(natureWins, 100, "pebble (nature) should beat mug (water) more often than not")
    }

    func testEveryAbilityGetsUsed() {
        var used = Set<AbilityID>()
        for x in catalog.types {
            for y in catalog.types.prefix(5) {
                for e in engine.fight(left: [f(x.id)], right: [f(y.id)], seed: 1).events where e.kind == .move {
                    used.insert(e.ability!)
                }
            }
        }
        XCTAssertEqual(used, Set(AbilityID.allCases))
    }
}
