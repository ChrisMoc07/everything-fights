import XCTest
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class PolishTests: XCTestCase {
    func testPayoutsFlyAndTheWalletGoesUp() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let before = model.coinsAvailable
        let claimed = await model.claimDaily()
        let paid = try XCTUnwrap(claimed)
        XCTAssertEqual(model.coinsAvailable, before + paid, "demo wallet is credited")
        XCTAssertEqual(model.payouts.count, 1)
        XCTAssertEqual(model.payouts.first?.amount, paid)
        XCTAssertGreaterThanOrEqual(model.payouts.first?.plan.coins ?? 0, RewardCascade.minCoins)
        model.finishPayout(model.payouts[0].id)
        XCTAssertTrue(model.payouts.isEmpty)
        model.payout(0, from: "nothing")
        XCTAssertTrue(model.payouts.isEmpty, "nothing to show for zero")
    }

    func testLooksAreSavedAndLimitedByMastery() {
        let model = AppModel(directory: tempDir(), demo: true)
        let cactus = model.catalog.type("cactus")!    // demo mastery 44 XP: level 4
        model.setLook(CardLook(finish: .ink, flare: .stardust), for: cactus)
        XCTAssertEqual(model.look(for: cactus), CardLook(finish: .ink, flare: .stardust))
        model.setLook(CardLook(finish: .gold, flare: .krackle), for: cactus)
        XCTAssertEqual(model.look(for: cactus), .plain, "gold and krackle need level 5")
        let pebble = model.catalog.type("pebble")!
        model.setLook(CardLook(finish: .foil), for: pebble)
        XCTAssertEqual(model.look(for: pebble), .plain)
    }

    func testNewTagsClearWhenYouLook() async {
        let dir = tempDir()
        let model = AppModel(directory: dir)
        model.state.onboarded = true
        _ = await model.scan(labels: [ClassifierLabel("cactus", 0.92)])
        let cactus = model.catalog.type("cactus")!
        XCTAssertTrue(model.state.isNew("cactus"))
        XCTAssertEqual(model.state.newTypeCount, 1)
        model.markSeen(cactus)
        XCTAssertFalse(model.state.isNew("cactus"))
        XCTAssertEqual(AppModel(directory: dir).state.newTypeCount, 0, "saved")
    }
}
