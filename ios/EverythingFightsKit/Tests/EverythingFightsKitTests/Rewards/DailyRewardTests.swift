import Foundation
import XCTest
@testable import EverythingFightsKit

final class DailyRewardTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testWeekCalendar() {
        let s = DailyStatus(day: "2026-10-19", claimedToday: false, streak: 2, todayAmount: 30, cycle: [20, 25, 30, 40, 50, 60, 100],
                            cycleIndex: 2, nextResetAt: "2026-10-20T00:00:00.000Z")
        XCTAssertEqual((0..<7).map { s.state(ofDay: $0) }, [.done, .done, .today, .ahead, .ahead, .ahead, .ahead])
        let after = DemoData.claimed(s)
        XCTAssertEqual(after.state(ofDay: 2), .done)
        XCTAssertEqual(after.streak, 3)
        XCTAssertNotNil(s.resetDate, "parses the server's timestamps")
    }

    func testCatalogCycleClimbsAndEndsBig() {
        let c = catalog.dailyRewards
        XCTAssertEqual(c.count, 7)
        XCTAssertEqual(c, c.sorted(), "never pays less for a longer streak")
        XCTAssertGreaterThanOrEqual(c.last!, 2 * c[5], "day 7 is the big one")
    }

    func testDecodesServerPayload() throws {
        let json = #"{"day":"2026-10-19","claimedToday":true,"streak":1,"todayAmount":20,"cycle":[20,25,30,40,50,60,100],"cycleIndex":0,"nextResetAt":"2026-10-20T00:00:00.000Z"}"#
        let s = try JSONDecoder().decode(DailyStatus.self, from: Data(json.utf8))
        XCTAssertTrue(s.claimedToday)
        XCTAssertEqual(s.state(ofDay: 0), .done)
    }
}
