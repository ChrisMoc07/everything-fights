import Foundation
import XCTest
@testable import EverythingFightsKit

final class SetBonusTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func bonus(_ id: String, owned: Int, claimed: Bool = false) -> SetBonus {
        let slots = (0..<6).map { SetBonus.Slot(id: "\(id)\($0)", owned: $0 < owned) }
        return SetBonus(id: id, name: id, reward: 100, fighters: slots, owned: owned, total: 6, complete: owned == 6, claimed: claimed)
    }

    func testEverySetPaysSomething() {
        for s in catalog.sets {
            XCTAssertGreaterThan(s.reward ?? 0, 0, s.id)
            XCTAssertFalse(catalog.types(in: s.id).isEmpty)
        }
    }

    func testClaimableFirstThenClosest() {
        let list = [bonus("a", owned: 2), bonus("b", owned: 6, claimed: true), bonus("c", owned: 6), bonus("d", owned: 5)]
        XCTAssertEqual(list.byUrgency.map(\.id), ["c", "d", "a", "b"])
        XCTAssertEqual(bonus("x", owned: 4).missing, ["x4", "x5"])
        XCTAssertEqual(bonus("x", owned: 3).fraction, 0.5)
    }
}
