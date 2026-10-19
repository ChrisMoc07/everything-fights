import Foundation
import XCTest
@testable import EverythingFightsKit

final class ActivityTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testEveryKindReadsLikeEnglish() {
        for item in DemoData.activity(catalog: catalog) {
            let d = item.describe(catalog)
            XCTAssertFalse(d.title.isEmpty)
            XCTAssertFalse(d.title.contains("_v"), "market ids never show: \(d.title)")
            XCTAssertFalse(d.detail.contains("_v"), "market ids never show: \(d.detail)")
            XCTAssertNotNil(item.date)
        }
    }

    func testWording() {
        let sold = ActivityItem(id: "t", at: "2026-10-19T10:00:00.000Z", kind: .trade, side: "sell", market: "cactus_v1", price: 12, quantity: 2)
        XCTAssertEqual(sold.describe(catalog).title, "Sold 2 × Cactus")
        XCTAssertEqual(sold.describe(catalog).detail, "Got 24 coins")
        let held = ActivityItem(id: "a", at: "2026-10-19T10:00:00.000Z", kind: .arena, role: "defense", opponent: "bob", result: "win", delta: 9, battleId: 1)
        XCTAssertEqual(held.describe(catalog).title, "Your defense held")
        XCTAssertEqual(held.describe(catalog).tone, .good)
        let lost = ActivityItem(id: "b", at: "2026-10-19T10:00:00.000Z", kind: .arena, role: "attack", opponent: "bob", result: "loss", delta: -11, battleId: 2)
        XCTAssertEqual(lost.describe(catalog).detail, "-11 rating")
    }

    func testDecodesServerPayload() throws {
        let json = """
        {"items":[{"id":"trade:t1","at":"2026-10-19T10:00:00.000Z","kind":"trade","side":"buy","market":"mug_v1","price":30,"quantity":1},
        {"id":"reward:daily:alice:2026-10-19","at":"2026-10-19T09:00:00.000Z","kind":"reward","source":"daily","coins":20},
        {"id":"arena:3","at":"2026-10-19T08:00:00.000Z","kind":"arena","role":"attack","opponent":"bobby","result":"win","delta":16,"battleId":3}]}
        """
        let feed = try JSONDecoder().decode(ActivityFeed.self, from: Data(json.utf8))
        XCTAssertEqual(feed.items.map(\.kind), [.trade, .reward, .arena])
        XCTAssertEqual(feed.items[1].describe(catalog).detail, "+20 coins")
    }
}
