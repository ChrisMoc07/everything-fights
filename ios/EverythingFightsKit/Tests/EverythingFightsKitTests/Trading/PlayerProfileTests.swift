import Foundation
import XCTest
@testable import EverythingFightsKit

final class PlayerProfileTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testDecodesAndFindsWhatYouLack() throws {
        let json = """
        {"playerId":"alice","binder":[{"id":"cat","count":1},{"id":"mug","count":2}],"distinct":2,"units":3,"completeSets":[],
        "arena":{"rating":1100,"league":"silver","wins":3,"losses":1}}
        """
        let p = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
        XCTAssertEqual(p.count(of: "mug"), 2)
        XCTAssertEqual(p.count(of: "parrot"), 0)
        XCTAssertEqual(p.youLack(["mug": 1]), ["cat"])
        XCTAssertEqual(p.arena?.league, "silver")
    }

    func testDemoBindersAreStableAndReal() {
        let a = DemoData.profile("pixel_paws", catalog: catalog)
        XCTAssertEqual(a, DemoData.profile("pixel_paws", catalog: catalog))
        XCTAssertFalse(a.binder.isEmpty)
        XCTAssertTrue(a.binder.allSatisfy { catalog.type($0.id) != nil && $0.count > 0 })
        let tiers = a.binder.map { catalog.type($0.id)!.tier }
        XCTAssertEqual(tiers, tiers.sorted(by: >), "rarest first, like the server")
        XCTAssertNotEqual(a.binder, DemoData.profile("mugshot", catalog: catalog).binder)
    }
}
