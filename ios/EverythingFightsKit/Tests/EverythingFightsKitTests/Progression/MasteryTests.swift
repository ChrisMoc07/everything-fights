import Foundation
import XCTest
@testable import EverythingFightsKit

final class MasteryTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testCurve() {
        XCTAssertEqual(Mastery.level(forXP: 0), 0)
        XCTAssertEqual(Mastery.level(forXP: 2), 0)
        XCTAssertEqual(Mastery.level(forXP: 3), 1)
        XCTAssertEqual(Mastery.level(forXP: 10_000), Mastery.maxLevel)
        XCTAssertEqual(Mastery.title(Mastery.maxLevel), "Master")
        XCTAssertEqual(Mastery.progress(forXP: 6), 0.5)
        XCTAssertEqual(Mastery.progress(forXP: 999), 1)
        XCTAssertEqual(Mastery.thresholds, Mastery.thresholds.sorted())
        XCTAssertEqual(Mastery.thresholds.count, Mastery.titles.count)
    }

    func testBattlesBuildMasteryAndCelebrateLevels() {
        var p = Progression()
        let book = CollectionBook(catalog: catalog, cards: [], ownedUnits: [:])
        let cactus = catalog.type("cactus")!
        let engine = BattleEngine(catalog: catalog)
        let r = engine.fight(left: [FighterTemplate(type: cactus, catalog: catalog)], right: [FighterTemplate(type: catalog.type("mug")!, catalog: catalog)], seed: 1)

        // a team with the same type twice still counts once
        let first = p.apply(.battle(won: true, team: [cactus, cactus], result: r), book: book, on: Date())
        XCTAssertEqual(p.masteryXP("cactus"), Mastery.winXP)
        XCTAssertTrue(first.contains(.mastery(cactus, level: 1)))

        let second = p.apply(.battle(won: false, team: [cactus], result: r), book: book, on: Date())
        XCTAssertEqual(p.masteryXP("cactus"), Mastery.winXP + Mastery.lossXP)
        XCTAssertFalse(second.contains { if case .mastery = $0 { true } else { false } })
        XCTAssertEqual(p.masteryLevel("mug"), 0, "only your own team learns")
    }

    func testOldSavesHaveNoMastery() throws {
        let p = try JSONDecoder().decode(Progression.self, from: Data(#"{"xp":10}"#.utf8))
        XCTAssertEqual(p.mastery, [:])
    }

    func testSwapsAndMasteryUnlockAchievements() {
        var p = Progression()
        let book = CollectionBook(catalog: catalog, cards: [], ownedUnits: [:])
        let got = p.apply(.swapped, book: book, on: Date())
        XCTAssertEqual(p.stats.swaps, 1)
        XCTAssertTrue(got.contains(.achievement("dealmaker")))
        XCTAssertTrue(got.contains(.xp(TrainerLevel.XP.swap)))

        let cactus = catalog.type("cactus")!
        let r = BattleEngine(catalog: catalog).fight(left: [FighterTemplate(type: cactus, catalog: catalog)],
                                                     right: [FighterTemplate(type: cactus, catalog: catalog)], seed: 9)
        var unlocked: [Reward] = []
        while p.masteryLevel("cactus") < Mastery.maxLevel {
            unlocked += p.apply(.battle(won: true, team: [cactus], result: r), book: book, on: Date())
        }
        XCTAssertEqual(p.stats.bestMastery, Mastery.maxLevel)
        XCTAssertTrue(unlocked.contains(.achievement("mastery_3")))
        XCTAssertTrue(unlocked.contains(.achievement("mastery_max")))
        XCTAssertEqual(unlocked.filter { if case .mastery = $0 { true } else { false } }.count, Mastery.maxLevel, "one toast per level")
    }
}
