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

    func testDemoTradesSetsAndSeasonMakeSense() {
        let state = DemoData.state(catalog: catalog)
        let box = DemoData.offers()
        let ids = (box.incoming + box.outgoing).flatMap { Array($0.give.fighters.keys) + Array($0.want.fighters.keys) }
        XCTAssertTrue(ids.allSatisfy { catalog.type($0) != nil }, "every fighter in a demo offer exists")
        XCTAssertTrue(box.incoming.allSatisfy { $0.to == DemoData.playerID })
        XCTAssertTrue(box.outgoing.allSatisfy { $0.from == DemoData.playerID })
        XCTAssertFalse(box.waiting.isEmpty, "something to accept on screen")
        // what you're asked for in an open offer, you actually own
        for o in box.waiting { for (id, n) in o.want.fighters { XCTAssertGreaterThanOrEqual(state.ownedUnits[id] ?? 0, n, id) } }

        let sets = DemoData.setBonuses(catalog: catalog, state: state)
        XCTAssertEqual(sets.count, catalog.sets.count)
        XCTAssertTrue(sets.contains { $0.claimable }, "one set ready to claim")
        XCTAssertTrue(sets.contains { !$0.complete })
        let claimed = sets.first { $0.claimable }!.markedClaimed()
        XCTAssertFalse(claimed.claimable)

        let season = DemoData.season(catalog: catalog)!
        XCTAssertTrue(season.last!.claimable)
        XCTAssertEqual(season.fightsToQualify, 0)
        XCTAssertFalse(season.withLast(season.last!.markedClaimed()).last!.claimable)

        let accepted = box.waiting[0].with(status: .accepted)
        XCTAssertEqual(box.replacing(accepted).waiting.count, box.waiting.count - 1)
    }

    func testDemoShowsOffLooksAndAFewNewTags() {
        let s = DemoData.state(catalog: catalog)
        XCTAssertNotEqual(s.progress.look(for: "cactus"), .plain, "the screenshot card wears a finish")
        XCTAssertEqual(s.progress.look(for: "cactus"), s.progress.looks["cactus"], "and it's actually unlocked")
        XCTAssertEqual(s.progress.look(for: "parrot"), s.progress.looks["parrot"])
        XCTAssertEqual(s.newTypeCount, 2)
    }
}
