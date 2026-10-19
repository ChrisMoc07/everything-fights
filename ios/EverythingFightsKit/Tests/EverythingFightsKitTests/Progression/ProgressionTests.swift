import XCTest
@testable import EverythingFightsKit

final class ProgressionTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }

    let day1 = Date(timeIntervalSince1970: 1_792_195_200) // 2026-10-17 00:00 UTC
    func day(_ n: Int, hour: Int = 12) -> Date { day1.addingTimeInterval(Double(n) * 86400 + Double(hour) * 3600) }
    func t(_ id: String) -> FighterType { catalog.type(id)! }
    func card(_ id: String, at date: Date) -> PersonalCard {
        PersonalCard(typeID: id, flavor: TemplateFlavorGenerator().make(for: t(id), seed: id), photoFilename: nil, discoveredAt: date)
    }

    func scan(_ s: inout GameState, _ id: String, on date: Date) -> [Reward] {
        let isNew = !s.cards.contains { $0.typeID == id }
        s.recordScan(card(id, at: date))
        return s.record(.scanned(t(id), isNewType: isNew), catalog: catalog, on: date)
    }

    func testLevelCurve() {
        XCTAssertEqual(TrainerLevel.level(forXP: 0).level, 1)
        XCTAssertEqual(TrainerLevel.level(forXP: 99).level, 1)
        XCTAssertEqual(TrainerLevel.level(forXP: 100).level, 2)
        XCTAssertEqual(TrainerLevel.level(forXP: 100 + 150).level, 3)
        let l = TrainerLevel.level(forXP: 120)
        XCTAssertEqual(l.into, 20)
        XCTAssertEqual(l.needed, 150)
        var last = 0
        for xp in stride(from: 0, to: 20_000, by: 37) {
            let lv = TrainerLevel.level(forXP: xp).level
            XCTAssertGreaterThanOrEqual(lv, last)
            last = lv
        }
    }

    func testQuestsAreTheSameForEveryoneAndChangeDaily() {
        let a = DailyQuests.make(on: day(0, hour: 1), catalog: catalog)
        let b = DailyQuests.make(on: day(0, hour: 23), catalog: catalog)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, 3)
        XCTAssertEqual(a[0].goal, .scanFromSet(DailyTheme.set(on: day(0), catalog: catalog).id), "first quest follows today's theme")
        let week = (0..<7).map { DailyQuests.make(on: day($0), catalog: catalog) }
        XCTAssertEqual(Set(week.map { $0[0].id }).count, 7, "ids are per day")
        XCTAssertGreaterThan(Set(week.map { "\($0[2].goal)" }).count, 1, "the bonus quest rotates")
        for q in week.flatMap({ $0 }) { XCTAssertFalse(q.title(catalog).isEmpty) }
    }

    func testFirstScanEarnsXPQuestAndAchievement() {
        var s = GameState()
        let theme = DailyTheme.set(on: day(0), catalog: catalog)
        let themed = catalog.types(in: theme.id).first!
        let rewards = scan(&s, themed.id, on: day(0))
        XCTAssertTrue(rewards.contains(.achievement("first_find")))
        XCTAssertTrue(rewards.contains { if case let .questComplete(q) = $0 { return q.id.hasSuffix("-theme") } else { return false } })
        guard case let .xp(gained) = rewards.first else { return XCTFail("XP comes first: \(rewards)") }
        XCTAssertEqual(gained, TrainerLevel.XP.scan + TrainerLevel.XP.newType + 60)
        XCTAssertEqual(s.progress.xp, gained)
        XCTAssertEqual(s.progress.stats.scans, 1)
        // the same quest can't pay twice
        let again = scan(&s, themed.id, on: day(0))
        XCTAssertFalse(again.contains { if case .questComplete = $0 { return true } else { return false } })
        XCTAssertEqual(again.first, .xp(TrainerLevel.XP.scan), "repeat finds earn less")
    }

    func testScanStreakCountsDaysAndBreaksOnAGap() {
        var s = GameState()
        _ = scan(&s, "mug", on: day(0))
        _ = scan(&s, "mug", on: day(0, hour: 20))
        XCTAssertEqual(s.progress.stats.scanStreak, 1, "same day twice is still one day")
        _ = scan(&s, "mug", on: day(1, hour: 0))
        let r = scan(&s, "mug", on: day(2, hour: 23))
        XCTAssertEqual(s.progress.stats.scanStreak, 3)
        XCTAssertTrue(r.contains(.achievement("scan_streak_3")))
        XCTAssertEqual(s.progress.stats.liveScanStreak(on: day(3)), 3, "still alive the next day")
        XCTAssertEqual(s.progress.stats.liveScanStreak(on: day(4)), 0, "a missed day shows as broken")
        _ = scan(&s, "mug", on: day(5))
        XCTAssertEqual(s.progress.stats.scanStreak, 1)
        XCTAssertEqual(s.progress.stats.bestScanStreak, 3)
    }

    func testBattlesFeedStatsQuestsAndStreaks() {
        var s = GameState()
        let engine = BattleEngine(catalog: catalog)
        let mine = [t("cactus")]
        var wins = 0, played = 0, best = 0, current = 0
        for seed in 0..<30 as Range<UInt64> {
            let r = engine.fight(left: mine.map { FighterTemplate(type: $0, catalog: catalog) },
                                 right: [FighterTemplate(type: t("mug"), catalog: catalog)], seed: seed)
            let won = r.winner == .left
            _ = s.record(.battle(won: won, team: mine, result: r), catalog: catalog, on: day(0))
            played += 1
            if won { wins += 1; current += 1; best = max(best, current) } else { current = 0 }
        }
        XCTAssertEqual(s.progress.stats.battlesPlayed, played)
        XCTAssertEqual(s.progress.stats.battlesWon, wins)
        XCTAssertEqual(s.progress.stats.bestWinStreak, best)
        XCTAssertGreaterThan(wins, 1)
        let winQuest = s.progress.quests.first { $0.goal == .winBattles }!
        XCTAssertTrue(winQuest.done)
        XCTAssertNotNil(s.progress.achievements["first_win"])
    }

    func testLevelUpUnlocksFramesAndFramesAreGated() {
        var p = Progression()
        p.selectFrame(.prism)
        XCTAssertEqual(p.frame, .classic, "locked frames can't be picked")
        let book = CollectionBook(catalog: catalog)
        var all: [Reward] = []
        for _ in 0..<40 { all += p.apply(.orderPlaced, book: book, on: day(0)) }
        for _ in 0..<40 { all += p.apply(.gauntletFloor(1), book: book, on: day(0)) }
        XCTAssertGreaterThanOrEqual(p.level, 3)
        XCTAssertTrue(all.contains(.frameUnlocked(.neon)))
        XCTAssertTrue(all.contains(.levelUp(2)))
        p.selectFrame(.neon)
        XCTAssertEqual(p.frame, .neon)
        XCTAssertTrue(all.contains(.achievement("trader")))
    }

    func testAchievementsUnlockOnceAndTrackProgress() {
        var s = GameState()
        var got: [String] = []
        for (i, ty) in catalog.types.enumerated() {
            for r in scan(&s, ty.id, on: day(i)) { if case let .achievement(a) = r { got.append(a) } }
        }
        XCTAssertEqual(got.count, Set(got).count, "each achievement fires once")
        for id in ["first_find", "collector_10", "set_complete", "completionist", "rare_find", "epic_find", "legendary_find", "scan_streak_7"] {
            XCTAssertTrue(got.contains(id), id)
        }
        let book = CollectionBook(catalog: catalog, cards: s.cards, ownedUnits: s.ownedUnits)
        let comp = Achievement.all.first { $0.id == "completionist" }!
        XCTAssertEqual(comp.progress(s.progress.stats, book), 30)
        XCTAssertEqual(Set(Achievement.all.map(\.id)).count, Achievement.all.count, "unique ids")
    }

    func testOldSavesLoadWithFreshProgress() throws {
        // a schema-1 save from the previous version: no progress, gauntlet or onboarded keys
        var old = GameState()
        old.recordScan(card("mug", at: day(0)))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        for k in ["progress", "gauntlet", "onboarded"] { json.removeValue(forKey: k) }
        json["schema"] = 1
        let loaded = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(loaded.cards.count, 1)
        XCTAssertEqual(loaded.progress, Progression())
        XCTAssertTrue(loaded.onboarded, "existing players skip onboarding")
        XCTAssertEqual(loaded.schema, 2)
        // and a full round trip keeps everything
        var s = loaded
        _ = scan(&s, "cactus", on: day(1))
        s.gauntlet = GauntletRun(seed: "x")
        let back = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }
}

final class GauntletTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }

    func testFloorsGrowAndAreDeterministic() {
        let team = [catalog.type("cactus")!]
        var run = GauntletRun(seed: "abc")
        var sizes: [Int] = []
        for _ in 0..<9 {
            let a = run.opponents(against: team, catalog: catalog)
            XCTAssertEqual(a, run.opponents(against: team, catalog: catalog), "same floor, same rivals")
            XCTAssertEqual(Set(a.map(\.id)).count, a.count, "no duplicates")
            sizes.append(a.count)
            _ = run.record(won: true)
        }
        XCTAssertEqual(sizes, [1, 1, 2, 2, 2, 2, 3, 3, 3])
    }

    func testFromFloorFiveTheLeadRivalCountersYou() {
        let lead = catalog.type("cactus")! // nature; fire beats nature
        var run = GauntletRun(seed: "counter")
        for _ in 1..<5 { _ = run.record(won: true) }
        XCTAssertEqual(run.floor, 5)
        let rivals = run.opponents(against: [lead], catalog: catalog)
        XCTAssertEqual(catalog.elements.multiplier(attacker: rivals[0].type.element, defender: lead.element), catalog.elements.advantage)
    }

    func testOneLossEndsTheRun() {
        var run = GauntletRun(seed: "end")
        XCTAssertEqual(run.record(won: true), 1)
        XCTAssertEqual(run.record(won: true), 2)
        XCTAssertNil(run.record(won: false))
        XCTAssertTrue(run.over)
        XCTAssertNil(run.record(won: true), "nothing counts after the run is over")
        XCTAssertEqual(run.floor, 3)
    }

    func testTypeChartCoversEveryPairing() {
        let rows = TypeChart.rows(catalog)
        XCTAssertEqual(rows.count, 16)
        XCTAssertEqual(rows.filter { $0.multiplier > 1 }.count, 4, "each element beats exactly one other")
        XCTAssertEqual(rows.filter { $0.multiplier < 1 }.count, 4)
    }
}
