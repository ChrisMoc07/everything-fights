import Foundation
import XCTest
@testable import EverythingFightsKit

final class TradingTests: XCTestCase {
    let catalog = try! Catalog.bundled()

    func testStakeReadsLikeEnglishAndHasAValue() {
        let s = Stake(coins: 50, fighters: ["mug": 2, "cat": 1])
        XCTAssertEqual(s.describe(catalog), "Cat, 2 × Mug, 50 coins")
        XCTAssertEqual(Stake().describe(catalog), "nothing")
        XCTAssertTrue(Stake(fighters: ["mug": 0]).isEmpty)
        let mug = catalog.type("mug")!.catalogValue, cat = catalog.type("cat")!.catalogValue
        XCTAssertEqual(s.value(catalog), 50 + 2 * mug + cat)
        XCTAssertEqual(s.value(catalog, prices: ["mug": 7]), 50 + 14 + cat, "market price beats catalog value")
    }

    func testOfferLooksDifferentFromEachSide() {
        let o = TradeOffer(id: 1, from: "alice", to: "bob", give: Stake(fighters: ["mug": 2]), want: Stake(fighters: ["cat": 1]),
                           note: "", status: .open, createdAt: "2026-10-19T12:00:00.000Z", expiresAt: "2026-10-22T12:00:00.000Z", resolvedAt: nil)
        let bob = o.view(for: "bob")
        XCTAssertTrue(bob.incoming)
        XCTAssertEqual(bob.other, "alice")
        XCTAssertEqual(bob.youGive, Stake(fighters: ["cat": 1]))
        XCTAssertEqual(bob.youGet, Stake(fighters: ["mug": 2]))
        let alice = o.view(for: "alice")
        XCTAssertFalse(alice.incoming)
        XCTAssertEqual(alice.youGive, Stake(fighters: ["mug": 2]))
        XCTAssertNotNil(o.expiresDate)
        XCTAssertEqual(OfferInbox(incoming: [o]).waiting.count, 1)
    }

    func testDraftCatchesEveryProblem() {
        var d = OfferDraft()
        XCTAssertEqual(d.problems(me: "me", coinsAvailable: 0, fightersAvailable: [:]), [.noRecipient, .empty])
        d.to = "me"
        d.bump("mug", by: 3, giving: true)
        d.give.coins = 100
        d.note = String(repeating: "x", count: 141)
        XCTAssertEqual(d.problems(me: "me", coinsAvailable: 50, fightersAvailable: ["mug": 2]),
                       [.toYourself, .noteTooLong, .cantAffordCoins, .dontOwnFighters])
        d.to = "bob"
        d.note = "deal?"
        d.bump("mug", by: -1, giving: true)
        d.bump("cat", by: 1, giving: false)
        XCTAssertEqual(d.problems(me: "me", coinsAvailable: 100, fightersAvailable: ["mug": 2]), [])
        d.bump("mug", by: -5, giving: true)
        XCTAssertNil(d.give.fighters["mug"], "zero drops the fighter")
        for id in catalog.types.prefix(7).map(\.id) { d.bump(id, by: 1, giving: false) }
        XCTAssertTrue(d.problems(me: "me", coinsAvailable: 100, fightersAvailable: [:]).contains(.tooManyFighters))
    }

    func testFairness() {
        XCTAssertEqual(Fairness(youGive: 100, youGet: 100).verdict, .fair)
        XCTAssertEqual(Fairness(youGive: 50, youGet: 100).verdict, .great)
        XCTAssertEqual(Fairness(youGive: 100, youGet: 50).verdict, .poor)
        XCTAssertEqual(Fairness(youGive: 0, youGet: 0).balance, 0)
        XCTAssertEqual(Fairness(youGive: 0, youGet: 10).balance, 1)
    }

    func testDecodesServerOffers() throws {
        let json = """
        {"incoming":[{"id":4,"from":"alice","to":"bob","give":{"coins":0,"fighters":{"mug":2}},"want":{"coins":10,"fighters":{}},
        "note":"hi","status":"expired","createdAt":"2026-10-19T12:00:00.000Z","expiresAt":"2026-10-22T12:00:00.000Z","resolvedAt":null}],"outgoing":[]}
        """
        let box = try JSONDecoder().decode(OfferInbox.self, from: Data(json.utf8))
        XCTAssertEqual(box.incoming[0].status, .expired)
        XCTAssertEqual(box.incoming[0].want.coins, 10)
        XCTAssertTrue(box.waiting.isEmpty)
    }
}
