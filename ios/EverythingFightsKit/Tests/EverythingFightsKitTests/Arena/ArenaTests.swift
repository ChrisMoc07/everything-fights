import Foundation
import XCTest
@testable import EverythingFightsKit

final class ArenaTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testLeaguesComeFromTheSharedCatalog() {
        let a = catalog.arena
        XCTAssertEqual(a.league(for: 0).id, "bronze")
        XCTAssertEqual(a.league(for: 1099).id, "bronze")
        XCTAssertEqual(a.league(for: 1100).id, "silver")
        XCTAssertEqual(a.league(for: 99_999).id, "champion")
        XCTAssertEqual(a.nextLeague(after: 1000)?.league.id, "silver")
        XCTAssertEqual(a.nextLeague(after: 1000)?.needed, 100)
        XCTAssertNil(a.nextLeague(after: 1700))
        XCTAssertEqual(a.leagueProgress(1175), 0.5, accuracy: 1e-9)
        XCTAssertEqual(a.leagueProgress(5000), 1)
        XCTAssertTrue(catalog.validate().isEmpty, catalog.validate().joined(separator: ", "))
        // league colors are real colors, distinct from each other
        let colors = a.leagues.map { RGB(hex: $0.color)! }
        for i in colors.indices { for j in colors.indices where i < j { XCTAssertGreaterThan(colors[i].distance(to: colors[j]), 0.1) } }
    }

    func testEloMatchesTheServer() {
        // same numbers as server/test/arena.test.ts
        XCTAssertEqual(Elo.delta(1000, vs: 1000, score: 1, k: 32), 16)
        XCTAssertEqual(Elo.delta(1000, vs: 1000, score: 0, k: 32), -16)
        XCTAssertEqual(Elo.delta(1000, vs: 1000, score: 0.5, k: 32), 0)
        XCTAssertLessThan(Elo.delta(1400, vs: 1000, score: 1, k: 32), 5)
        XCTAssertGreaterThan(Elo.delta(1000, vs: 1400, score: 1, k: 32), 27)
        // zero-sum for any pairing
        for a in stride(from: 600, through: 2000, by: 137) {
            for b in stride(from: 600, through: 2000, by: 191) {
                XCTAssertEqual(Elo.delta(a, vs: b, score: 1, k: 32), -Elo.delta(b, vs: a, score: 0, k: 32))
            }
        }
    }

    func fight(seed: UInt64, a: [String], d: [String], tamper: Bool = false) -> ArenaFight {
        let r = BattleEngine(catalog: catalog).fight(left: a.map { FighterTemplate(type: catalog.type($0)!, catalog: catalog) },
                                                     right: d.map { FighterTemplate(type: catalog.type($0)!, catalog: catalog) }, seed: seed)
        return ArenaFight(battleId: 1, opponent: "bob", seed: String(seed), attackerTeam: a, defenderTeam: d,
                          result: r.winner == .left ? "win" : "loss", rounds: r.rounds,
                          eventsHash: tamper ? "0000000000000000" : r.eventsHash,
                          rating: RatingChange(before: 1000, after: 1016, delta: 16), opponentRating: RatingChange(before: 1000, after: 984, delta: nil),
                          fightsLeftToday: 19, role: nil, at: nil)
    }

    func testReplayVerifiesTheFingerprint() throws {
        let ok = fight(seed: 18_446_744_073_709_551_557, a: ["kettle", "cactus"], d: ["cat"])
        XCTAssertTrue(try XCTUnwrap(ArenaReplay.replay(ok, catalog: catalog)).verified)
        let bad = fight(seed: 42, a: ["kettle"], d: ["cat"], tamper: true)
        XCTAssertFalse(try XCTUnwrap(ArenaReplay.replay(bad, catalog: catalog)).verified)
    }

    func testReplayRefusesBrokenInput() {
        var f = fight(seed: 7, a: ["kettle"], d: ["cat"])
        f = ArenaFight(battleId: 1, opponent: "x", seed: "not-a-number", attackerTeam: f.attackerTeam, defenderTeam: f.defenderTeam,
                       result: f.result, rounds: f.rounds, eventsHash: f.eventsHash, rating: f.rating, opponentRating: f.opponentRating,
                       fightsLeftToday: nil, role: nil, at: nil)
        XCTAssertNil(ArenaReplay.replay(f, catalog: catalog))
        let unknown = ArenaFight(battleId: 1, opponent: "x", seed: "7", attackerTeam: ["dragon"], defenderTeam: ["cat"], result: "win", rounds: 1,
                                 eventsHash: "", rating: f.rating, opponentRating: f.opponentRating, fightsLeftToday: nil, role: nil, at: nil)
        XCTAssertNil(ArenaReplay.replay(unknown, catalog: catalog))
    }

    func testDecodesServerPayloads() throws {
        // copied from a real server response
        let json = """
        {"playerId":"alice","rating":1016,"league":"bronze","rank":1,"wins":1,"losses":0,"draws":0,"defense":["mug"],
         "defenseValid":true,"fightsLeftToday":19,"recent":[{"battleId":3,"opponent":"bobby","seed":"8919","attackerTeam":["mug"],
         "defenderTeam":["pebble"],"result":"win","rounds":21,"eventsHash":"a1b2c3d4e5f60718","rating":{"before":1000,"after":1016,"delta":16},
         "opponentRating":{"before":1000,"after":984},"fightsLeftToday":0,"role":"attack","at":"2026-10-19T12:00:00.000Z"}]}
        """
        let p = try JSONDecoder().decode(ArenaProfile.self, from: Data(json.utf8))
        XCTAssertEqual(p.recent.first?.won, true)
        XCTAssertEqual(p.recent.first?.rating.delta, 16)
        XCTAssertFalse(p.recent[0].isDefense)
    }

    func testArenaProgressAndAchievements() {
        var s = GameState()
        let now = Date(timeIntervalSince1970: 1_792_195_200)
        let r1 = s.record(.arena(won: true, rating: 1016), catalog: catalog, on: now)
        XCTAssertTrue(r1.contains(.achievement("arena_win")))
        XCTAssertTrue(r1.contains(.xp(TrainerLevel.XP.arenaWin)))
        XCTAssertEqual(s.progress.stats.arenaWins, 1)
        let r2 = s.record(.arena(won: false, rating: 1260), catalog: catalog, on: now)
        XCTAssertTrue(r2.contains(.achievement("arena_gold")), "best rating counts even on a loss")
        XCTAssertEqual(s.progress.stats.arenaBestRating, 1260)
        _ = s.record(.arena(won: false, rating: 1200), catalog: catalog, on: now)
        XCTAssertEqual(s.progress.stats.arenaBestRating, 1260, "best never goes down")
        // old saves without arena fields still load
        let old = try! JSONDecoder().decode(PlayerStats.self, from: Data(#"{"scans":3}"#.utf8))
        XCTAssertEqual(old.arenaWins, 0)
    }

    func testDefendersSeeTheBattleFromTheirSide() throws {
        let f = fight(seed: 99, a: ["kettle", "cactus"], d: ["cat", "dog"])
        let replay = try XCTUnwrap(ArenaReplay.replay(f, catalog: catalog))
        let attack = replay.perspective(isDefense: false)
        let defense = replay.perspective(isDefense: true)
        XCTAssertEqual(attack.mine.map(\.id), ["kettle", "cactus"])
        XCTAssertEqual(defense.mine.map(\.id), ["cat", "dog"])
        XCTAssertEqual(defense.result.winner, attack.result.winner.map { $0 == .left ? .right : .left })
        XCTAssertEqual(defense.result.events.count, attack.result.events.count)
        XCTAssertTrue(zip(defense.result.events, attack.result.events).allSatisfy { $0.side != $1.side && $0.fighter == $1.fighter })
        XCTAssertEqual(defense.result.mirrored(), attack.result, "mirroring twice is the identity")
        // the defender's view still plays: Juice can time it
        XCTAssertFalse(Juice.beats(for: defense.result, catalog: catalog).isEmpty)
    }

    func testDemoArenaFightsAreRealBattles() throws {
        let opp = DemoData.opponents(catalog: catalog)[0]
        let f = DemoData.arenaFight(opponent: opp, team: ["kettle", "cactus"], myRating: 1318, catalog: catalog, seed: 1234)
        XCTAssertTrue(try XCTUnwrap(ArenaReplay.replay(f, catalog: catalog)).verified)
        XCTAssertEqual(f.rating.after - f.rating.before, -(f.opponentRating.after - f.opponentRating.before))
        let s = DemoData.snapshot(market: "cactus_v1", catalog: catalog)
        XCTAssertLessThan(s.bestBid!, s.bestAsk!)
        XCTAssertEqual(s.bids.map(\.price), s.bids.map(\.price).sorted(by: >), "bids best first")
        XCTAssertEqual(s.asks.map(\.price), s.asks.map(\.price).sorted(), "asks best first")
        let before = DemoData.arenaProfile(catalog: catalog)
        let after = DemoData.profile(before, after: f, catalog: catalog)
        XCTAssertEqual(after.rating, f.rating.after)
        XCTAssertEqual(after.wins + after.losses + after.draws, before.wins + before.losses + before.draws + 1)
        XCTAssertEqual(after.recent.first?.battleId, f.battleId)
        XCTAssertEqual(after.fightsLeftToday, before.fightsLeftToday - 1)
        let me = DemoData.me(catalog: catalog, state: DemoData.state(catalog: catalog))
        XCTAssertEqual(me.coins.available, me.coins.owned - me.coins.reserved)
    }
}
