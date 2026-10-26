import Foundation
import XCTest
@testable import EverythingFightsKit

final class RewardCascadeTests: XCTestCase {
    func testBiggerPayoutsLookBiggerButNeverASwarm() {
        let amounts = [1, 20, 60, 150, 400, 700, 5_000, 1_000_000]
        let plans = amounts.map { RewardCascade.plan(amount: $0) }
        XCTAssertEqual(plans.map(\.coins), plans.map(\.coins).sorted(), "never fewer coins for more money")
        XCTAssertTrue(plans.allSatisfy { $0.coins >= RewardCascade.minCoins && $0.coins <= RewardCascade.maxCoins })
        XCTAssertGreaterThan(plans[5].weight, plans[1].weight)
        XCTAssertLessThan(plans.last!.total, 1.5, "short enough to tap through")
    }

    func testLayersAreStaggeredInTheReadableRange() {
        let p = RewardCascade.plan(amount: 150)
        XCTAssertEqual(p.sparkAt, 0)
        XCTAssertGreaterThanOrEqual(p.fountainAt - p.sparkAt, 0.06)
        XCTAssertLessThanOrEqual(p.fountainAt - p.sparkAt, 0.15)
        XCTAssertGreaterThanOrEqual(p.countAt - p.fountainAt, 0.04)
        XCTAssertEqual(p.launch(0), p.fountainAt)
        XCTAssertEqual(p.lastLanding, p.launch(p.coins - 1) + p.flight, accuracy: 1e-9)
    }

    func testReduceMotionSkipsTheFlight() {
        let p = RewardCascade.plan(amount: 150, reduceMotion: true)
        XCTAssertEqual(p.coins, 0)
        XCTAssertEqual(p.lastLanding, 0)
        XCTAssertLessThanOrEqual(p.total, 0.3)
    }
}

final class RevealScriptTests: XCTestCase {
    func testClimbsToTheRealTierInOrderAndInTime() {
        for tier in Tier.allCases {
            for seed in 0..<40 {
                let s = RevealScript.make(final: tier, charge: Style.tier(tier, catalog: try! Catalog.bundled()).charge, seed: "\(seed)")
                XCTAssertEqual(s.finalTier, tier)
                XCTAssertEqual(s.steps.first?.tier, .common)
                XCTAssertEqual(s.steps.map(\.at), s.steps.map(\.at).sorted(), "time only goes forward")
                XCTAssertLessThan(s.steps.last!.at, s.revealAt, "the card comes after the last color")
                // never skips a tier on the way up, and only a tease ever goes down
                for (a, b) in zip(s.steps, s.steps.dropFirst()) {
                    if b.tier < a.tier { XCTAssertTrue(b.fakeOut) } else { XCTAssertLessThanOrEqual(b.tier.order - a.tier.order, 1) }
                }
                XCTAssertEqual(s.tier(at: s.revealAt), tier)
            }
        }
    }

    func testSameSeedSameShowAndFakeOutsAreRare() {
        XCTAssertEqual(RevealScript.make(final: .epic, charge: 1.7, seed: "x"), RevealScript.make(final: .epic, charge: 1.7, seed: "x"))
        let rare = (0..<400).map { RevealScript.make(final: .rare, charge: 1.2, seed: "\($0)") }
        let hangs = rare.filter { $0.steps.contains(where: \.fakeOut) }.count
        XCTAssertGreaterThan(hangs, 80)
        XCTAssertLessThan(hangs, 200)
        let commons = (0..<400).map { RevealScript.make(final: .common, charge: 0.5, seed: "\($0)") }
        let teases = commons.filter { $0.steps.count > 1 }.count
        XCTAssertGreaterThan(teases, 50)
        XCTAssertLessThan(teases, 160)
    }

    func testRisingGapsGetShorter() {
        let s = RevealScript.make(final: .legendary, charge: 2.2, seed: "no-hang-\(0)")
        let ups = s.steps.filter { !$0.fakeOut }.map(\.at)
        let gaps = zip(ups, ups.dropFirst()).map { $1 - $0 }
        XCTAssertEqual(gaps, gaps.sorted(by: >), "each jump comes sooner than the one before")
    }

    func testReduceMotionGoesStraightToTheAnswer() {
        let s = RevealScript.make(final: .epic, charge: 1.7, seed: "x", reduceMotion: true)
        XCTAssertEqual(s.steps.map(\.tier), [.epic])
        XCTAssertLessThan(s.revealAt, 0.5)
    }
}

final class CardLookTests: XCTestCase {
    func testUnlocksFollowMastery() {
        XCTAssertEqual(CardFinish.allCases.map(\.unlockLevel), CardFinish.allCases.map(\.unlockLevel).sorted())
        XCTAssertEqual(CardFlare.allCases.map(\.unlockLevel), CardFlare.allCases.map(\.unlockLevel).sorted())
        XCTAssertTrue(CardFinish.allCases.allSatisfy { $0.unlockLevel <= Mastery.maxLevel })
        XCTAssertTrue(CardFlare.allCases.allSatisfy { $0.unlockLevel <= Mastery.maxLevel })
        let gold = CardLook(finish: .gold, flare: .krackle)
        XCTAssertEqual(gold.allowed(atMastery: 0), .plain)
        XCTAssertEqual(gold.allowed(atMastery: 5), gold)
        XCTAssertEqual(CardLook(finish: .prism, flare: .stardust).allowed(atMastery: 3), CardLook(finish: .prism, flare: .none))
        XCTAssertEqual(Progression.unlocks(atMasteryLevel: 1).finishes, [.foil])
        XCTAssertTrue(Progression.unlocks(atMasteryLevel: 0).finishes.isEmpty)
    }

    func testYouCanOnlyWearWhatYouUnlocked() throws {
        var p = Progression()
        p.setLook(CardLook(finish: .gold, flare: .krackle), for: "cactus")
        XCTAssertEqual(p.look(for: "cactus"), .plain)
        p.mastery["cactus"] = Mastery.thresholds[2]
        p.setLook(CardLook(finish: .prism, flare: .glimmer), for: "cactus")
        XCTAssertEqual(p.look(for: "cactus"), CardLook(finish: .prism, flare: .glimmer))
        // survives a save, and old saves load with no looks
        let back = try JSONDecoder().decode(Progression.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.look(for: "cactus"), CardLook(finish: .prism, flare: .glimmer))
        XCTAssertEqual(try JSONDecoder().decode(Progression.self, from: Data("{}".utf8)).looks, [:])
    }
}

final class LeagueRoadTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testRoadMarksWhereYouAre() {
        let cfg = catalog.arena
        let road = LeagueRoad(config: cfg, rating: 1_320)
        XCTAssertEqual(road.stops.map(\.league.id), cfg.leagues.map(\.id))
        XCTAssertEqual(road.stops.filter(\.isCurrent).map(\.league.id), ["gold"])
        XCTAssertEqual(road.stops.filter(\.reached).count, 3)
        let gold = road.stops.first { $0.league.id == "gold" }!
        XCTAssertEqual(gold.progress, Double(1_320 - 1_250) / Double(1_400 - 1_250), accuracy: 1e-9)
        XCTAssertTrue(road.stops.allSatisfy { $0.seasonReward > 0 })
        XCTAssertEqual(LeagueRoad(config: cfg, rating: 0).overall, 0)
        XCTAssertEqual(LeagueRoad(config: cfg, rating: 9_999).overall, 1)
        let a = LeagueRoad(config: cfg, rating: 1_000).overall, b = LeagueRoad(config: cfg, rating: 1_500).overall
        XCTAssertLessThan(a, b)
    }
}

final class NewTagTests: XCTestCase {
    func testNewUntilYouLook() throws {
        var s = GameState()
        let catalog = try Catalog.bundled()
        let cactus = catalog.type("cactus")!
        s.recordScan(PersonalCard(typeID: "cactus", flavor: TemplateFlavorGenerator().make(for: cactus, seed: "x"), photoFilename: nil))
        XCTAssertTrue(s.isNew("cactus"))
        XCTAssertFalse(s.isNew("mug"), "not found yet, so not new")
        XCTAssertEqual(s.newTypeCount, 1)
        s.markSeen("cactus")
        XCTAssertFalse(s.isNew("cactus"))
        XCTAssertEqual(s.newTypeCount, 0)
    }

    func testOldSavesDontLightUpEverything() throws {
        var s = GameState()
        let catalog = try Catalog.bundled()
        s.recordScan(PersonalCard(typeID: "mug", flavor: TemplateFlavorGenerator().make(for: catalog.type("mug")!, seed: "y"), photoFilename: nil))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
        json.removeValue(forKey: "seenTypes")
        let old = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(old.isNew("mug"))
    }
}
