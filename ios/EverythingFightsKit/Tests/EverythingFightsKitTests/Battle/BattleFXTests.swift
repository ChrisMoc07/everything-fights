import Foundation
import XCTest
@testable import EverythingFightsKit

final class BattleFXTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testEveryMoveHasItsOwnLook() {
        // every event that can happen in the golden battles gets an effect or is deliberately text-only
        var seen = Set<String>()
        var rng = SeededRandom("fx")
        let engine = BattleEngine(catalog: catalog)
        for _ in 0..<200 {
            let l = (0..<3).map { _ in FighterTemplate(type: rng.pick(catalog.types), catalog: catalog) }
            let r = (0..<3).map { _ in FighterTemplate(type: rng.pick(catalog.types), catalog: catalog) }
            for e in engine.fight(left: l, right: r, seed: rng.next()).events {
                let fx = BattleFX.effect(for: e, actorElement: catalog.type(e.fighter)!.element)
                if let fx {
                    XCTAssertGreaterThan(fx.count, 0)
                    XCTAssertLessThanOrEqual(fx.duration, 1.0, "effects never hold up the fight")
                    seen.insert(fx.shape.rawValue)
                }
            }
        }
        XCTAssertEqual(seen, Set(BattleFX.Shape.allCases.map(\.rawValue)), "every effect shape shows up in real fights")
    }

    func testCritsLookDifferentFromNormalHits() {
        let base = BattleEngine.Event(round: 1, side: .left, fighter: "mug", kind: .damage, ability: .strike, amount: 9, crit: false, targetHP: 1)
        let crit = BattleEngine.Event(round: 1, side: .left, fighter: "mug", kind: .damage, ability: .strike, amount: 9, crit: true, targetHP: 1)
        let a = BattleFX.effect(for: base, actorElement: .water)!
        let b = BattleFX.effect(for: crit, actorElement: .water)!
        XCTAssertNotEqual(a.color, b.color)
        XCTAssertGreaterThan(b.count, a.count)
    }

    func testArenaBackdropsKeepTextReadable() {
        for e in Element.allCases {
            let a = BattleFX.arena(for: e)
            XCTAssertGreaterThanOrEqual(Style.textPrimary.contrast(with: a.top), 7, "\(e)")
        }
    }
}
