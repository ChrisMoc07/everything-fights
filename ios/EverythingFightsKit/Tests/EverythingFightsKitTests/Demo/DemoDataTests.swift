import Foundation
import XCTest
@testable import EverythingFightsKit

final class DemoDataTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testDemoIsFullAndConsistent() {
        let now = Date(timeIntervalSince1970: 1_792_195_200)
        let s = DemoData.state(catalog: catalog, now: now)
        XCTAssertEqual(s.cards.count, DemoData.foundTypes.count)
        XCTAssertTrue(DemoData.foundTypes.allSatisfy { catalog.type($0) != nil })
        let tiers = Set(s.cards.compactMap { catalog.type($0.typeID)?.tier })
        XCTAssertTrue(tiers.contains(.epic) || tiers.contains(.rare), "demo shows off foil")
        XCTAssertFalse(tiers.contains(.legendary), "the legendary slot stays empty and glowing")
        XCTAssertTrue(tiers.contains(.epic), "demo has an epic to show the strongest foil")
        XCTAssertTrue(s.actions.isEmpty)
        XCTAssertGreaterThan(s.progress.level, 3)
        XCTAssertFalse(s.progress.achievements.isEmpty)
        XCTAssertEqual(s.progress.quests.count, 3)
        // it round-trips through the save file
        let data = try! JSONEncoder().encode(s)
        XCTAssertEqual(try! JSONDecoder().decode(GameState.self, from: data), s)
        XCTAssertEqual(DemoData.state(catalog: catalog, now: now), s, "deterministic")

        let o = DemoData.overview(catalog: catalog)
        XCTAssertEqual(o.markets.count, catalog.types.count)
        XCTAssertTrue(o.markets.allSatisfy { $0.bestBid! < $0.bestAsk! && $0.spark.count == 24 })
        let h = DemoData.history(market: "cactus_v1", catalog: catalog, now: now)
        XCTAssertEqual(h.candles.count, 48)
        XCTAssertTrue(h.candles.allSatisfy { $0.low <= min($0.open, $0.close) && $0.high >= max($0.open, $0.close) })
        XCTAssertEqual(h.candles.map(\.t), h.candles.map(\.t).sorted())

        let p = DemoData.arenaProfile(catalog: catalog)
        XCTAssertEqual(p.league, catalog.arena.league(for: p.rating).id)
        XCTAssertTrue(p.recent.contains { $0.isDefense } && p.recent.contains { !$0.isDefense })
        for f in p.recent {
            let replay = ArenaReplay.replay(f, catalog: catalog)
            XCTAssertEqual(replay?.verified, true, "demo history must replay as verified")
            let view = replay!.perspective(isDefense: f.isDefense)
            XCTAssertEqual(view.result.winner == .left, f.won, "the viewer's side wins exactly when the record says so")
            XCTAssertEqual(view.mine.map(\.id), f.isDefense ? f.defenderTeam : f.attackerTeam)
        }
        // ratings chain: each fight starts where the previous one ended
        let chron = Array(p.recent.reversed())
        for (a, b) in zip(chron, chron.dropFirst()) { XCTAssertEqual(a.rating.after, b.rating.before) }
        XCTAssertEqual(chron.last?.rating.after, p.rating)
        XCTAssertTrue(DemoData.opponents(catalog: catalog).allSatisfy { $0.team.allSatisfy { catalog.type($0) != nil } })
        XCTAssertEqual(DemoData.arenaLeaderboard(catalog: catalog).players.map(\.rating), DemoData.arenaLeaderboard(catalog: catalog).players.map(\.rating).sorted(by: >))
    }
}
