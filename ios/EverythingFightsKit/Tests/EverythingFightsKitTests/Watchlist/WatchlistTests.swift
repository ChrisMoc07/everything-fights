import Foundation
import XCTest
@testable import EverythingFightsKit

final class WatchlistTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func summary(_ id: String, last: Int?) -> MarketSummary {
        MarketSummary(market: "\(id)_v1", last: last, change24h: nil, volume24h: 0, bestBid: nil, bestAsk: nil, spark: [])
    }

    func testToggle() {
        var w = Watchlist()
        w.toggle("cactus")
        XCTAssertTrue(w.contains("cactus"))
        w.toggle("cactus")
        XCTAssertFalse(w.contains("cactus"))
    }

    func testAlertsFireOnceWhenThePriceCrosses() {
        var w = Watchlist()
        let below = w.addAlert(typeID: "cactus", direction: .below, price: 20)!
        w.addAlert(typeID: "parrot", direction: .above, price: 150)
        XCTAssertTrue(w.contains("cactus"), "an alert watches the fighter too")
        XCTAssertTrue(w.check([summary("cactus", last: 25), summary("parrot", last: 120)], catalog: catalog).isEmpty)
        XCTAssertEqual(w.check([summary("cactus", last: 19)], catalog: catalog).map(\.id), [below.id])
        XCTAssertTrue(w.check([summary("cactus", last: 15)], catalog: catalog).isEmpty, "only once")
        w.rearm(below.id)
        XCTAssertEqual(w.check([summary("cactus", last: 15)], catalog: catalog).count, 1)
        XCTAssertEqual(w.check([summary("parrot", last: 150)], catalog: catalog).count, 1, "exactly at the price counts")
        XCTAssertTrue(w.check([summary("pebble", last: nil)], catalog: catalog).isEmpty, "no price, no alert")
    }

    func testLimitsAndRemoval() {
        var w = Watchlist()
        XCTAssertNil(w.addAlert(typeID: "mug", direction: .above, price: 0))
        for _ in 0..<Watchlist.maxAlerts { w.addAlert(typeID: "mug", direction: .above, price: 10) }
        XCTAssertNil(w.addAlert(typeID: "mug", direction: .above, price: 10))
        w.removeAlert(w.alerts[0].id)
        XCTAssertEqual(w.alerts.count, Watchlist.maxAlerts - 1)
        XCTAssertEqual(w.alerts(for: "mug").count, Watchlist.maxAlerts - 1)
    }

    func testSavedWithTheGameAndOldSavesStillLoad() throws {
        var s = GameState()
        s.watchlist.addAlert(typeID: "cactus", direction: .below, price: 9)
        let back = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.watchlist, s.watchlist)
        let old = try JSONDecoder().decode(GameState.self, from: Data(#"{"schema":2,"cards":[]}"#.utf8))
        XCTAssertTrue(old.watchlist.alerts.isEmpty)
    }
}
