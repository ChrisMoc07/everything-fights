import Foundation
import XCTest
@testable import EverythingFightsKit

final class SeasonTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var season: SeasonConfig { catalog.arena.season! }
    let iso = ISO8601DateFormatter()

    func testWeeksCountFromTheEpochLikeTheServer() {
        XCTAssertEqual(season.number(at: iso.date(from: "2026-01-04T23:59:59Z")!), 0)
        XCTAssertEqual(season.number(at: iso.date(from: "2026-01-05T00:00:00Z")!), 1)
        XCTAssertEqual(season.number(at: iso.date(from: "2026-10-21T12:00:00Z")!), 42, "same as server/test/progress.test.ts")
        XCTAssertEqual(season.ends(1), iso.date(from: "2026-01-12T00:00:00Z"))
    }

    func testEveryLeagueHasAReward() {
        for l in catalog.arena.leagues { XCTAssertGreaterThan(season.rewards[l.id] ?? 0, 0, l.id) }
        let paid = catalog.arena.leagues.map { season.rewards[$0.id]! }
        XCTAssertEqual(paid, paid.sorted(), "higher leagues pay more")
    }

    func testCountdown() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(countdown(from: now, to: now.addingTimeInterval(2 * 86_400 + 4 * 3600 + 59)), "2d 4h")
        XCTAssertEqual(countdown(from: now, to: now.addingTimeInterval(5 * 3600 + 12 * 60)), "5h 12m")
        XCTAssertEqual(countdown(from: now, to: now.addingTimeInterval(20)), "1m")
        XCTAssertEqual(countdown(from: now, to: now.addingTimeInterval(-5)), "0m")
    }

    func testStatusDecodesAndCountsWhatsLeft() throws {
        let json = """
        {"current":{"number":42,"startsAt":"2026-10-19T00:00:00.000Z","endsAt":"2026-10-26T00:00:00.000Z","rating":1012,"league":"bronze",
        "fights":1,"reward":40,"eligible":false,"claimed":false},
        "last":{"number":41,"startsAt":"2026-10-12T00:00:00.000Z","endsAt":"2026-10-19T00:00:00.000Z","rating":1120,"league":"silver",
        "fights":5,"reward":80,"eligible":true,"claimed":false},"minFights":3,"rewards":{"bronze":40}}
        """
        let s = try JSONDecoder().decode(SeasonStatus.self, from: Data(json.utf8))
        XCTAssertEqual(s.fightsToQualify, 2)
        XCTAssertTrue(s.last!.claimable)
        XCTAssertNotNil(s.current!.endDate)
    }
}
