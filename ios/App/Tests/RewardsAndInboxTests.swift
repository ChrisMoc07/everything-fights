import XCTest
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class RewardsAndInboxTests: XCTestCase {
    func testDailyRewardPaysOnceInDemo() async {
        let model = AppModel(directory: tempDir(), demo: true)
        let before = model.daily!
        XCTAssertFalse(before.claimedToday)
        let paid = await model.claimDaily()
        XCTAssertEqual(paid, before.todayAmount)
        XCTAssertTrue(model.daily!.claimedToday)
        let again = await model.claimDaily()
        XCTAssertNil(again, "second claim pays nothing")
    }

    func testPriceAlertPopsAToastOnce() {
        let model = AppModel(directory: tempDir(), demo: true)
        let cactus = model.catalog.type("cactus")!
        let now = model.summary(for: cactus)!.last!
        model.addAlert(cactus, direction: .above, price: now)   // already there: fires right away
        XCTAssertTrue(model.toasts.contains { $0.title.contains("Cactus") })
        let count = model.toasts.count
        model.checkAlerts()
        XCTAssertEqual(model.toasts.count, count, "doesn't fire twice")
        XCTAssertTrue(model.isWatched(cactus))
        model.toggleWatch(cactus)
        XCTAssertFalse(model.isWatched(cactus))
    }

    func testInboxCountsNewThingsUntilOpened() {
        UserDefaults.standard.removeObject(forKey: "activitySeenAt")
        let model = AppModel(directory: tempDir(), demo: true)
        XCTAssertEqual(model.unreadActivity, model.activity.count)
        model.markActivitySeen()
        XCTAssertEqual(model.unreadActivity, 0)
    }

    func testArenaFightsInTheInboxCanBeReplayed() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let fight = try XCTUnwrap(model.arena?.recent.first)
        let match = await model.arenaReplay(battleId: fight.battleId)
        XCTAssertNotNil(match)
    }
}
