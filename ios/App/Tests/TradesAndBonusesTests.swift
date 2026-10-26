import XCTest
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class TradesAndBonusesTests: XCTestCase {
    func testSendAcceptAndCloseOffersInDemo() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let waiting = model.offers.waiting.count
        XCTAssertGreaterThan(waiting, 0)
        XCTAssertGreaterThan(model.tradableFighters["mug"] ?? 0, 0)

        var draft = OfferDraft(to: "pixel_paws")
        draft.bump("mug", by: 1, giving: true)
        draft.bump("goldfish", by: 1, giving: false)
        let sent = await model.send(draft)
        XCTAssertTrue(sent)
        XCTAssertEqual(model.offers.outgoing.first?.to, "pixel_paws")
        XCTAssertEqual(model.offers.outgoing.first?.status, .open)

        // a bad draft is refused with words, not codes
        var bad = OfferDraft(to: "pixel_paws")
        bad.give.coins = 1_000_000
        let refused = await model.send(bad)
        XCTAssertFalse(refused)
        XCTAssertEqual(model.offerError, "You don't have that many coins free.")

        let incoming = try XCTUnwrap(model.offers.waiting.first)
        await model.accept(incoming)
        XCTAssertEqual(model.offers.waiting.count, waiting - 1)
        XCTAssertTrue(model.toasts.contains { $0.title == "Trade done" })

        let other = try XCTUnwrap(model.offers.waiting.first)
        await model.close(other)
        XCTAssertEqual(model.offers.incoming.first { $0.id == other.id }?.status, .declined)
        let mine = try XCTUnwrap(model.offers.outgoing.first)
        await model.close(mine)
        XCTAssertEqual(model.offers.outgoing.first?.status, .canceled)
    }

    func testFairnessUsesMarketPrices() {
        let model = AppModel(directory: tempDir(), demo: true)
        let even = model.fairness(give: Stake(fighters: ["mug": 1]), get: Stake(fighters: ["mug": 1]))
        XCTAssertEqual(even.verdict, .fair)
        let rip = model.fairness(give: Stake(fighters: ["parrot": 1]), get: Stake(coins: 1))
        XCTAssertEqual(rip.verdict, .poor)
    }

    func testSetBonusAndSeasonPayOnce() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let set = try XCTUnwrap(model.setBonuses.first { $0.claimable })
        let paid = await model.claim(set)
        XCTAssertEqual(paid, set.reward)
        XCTAssertEqual(model.setBonus(set.id)?.claimed, true)
        let again = await model.claim(model.setBonus(set.id)!)
        XCTAssertNil(again)

        let last = try XCTUnwrap(model.season?.last)
        let season = await model.claimSeason()
        XCTAssertEqual(season, last.reward)
        XCTAssertEqual(model.season?.last?.claimed, true)
        let twice = await model.claimSeason()
        XCTAssertNil(twice)
    }

    func testMasteryLevelUpShowsAToast() {
        let model = AppModel(directory: tempDir(), demo: true)
        let pebble = model.catalog.type("pebble")!
        XCTAssertEqual(model.progress.masteryLevel("pebble"), 0)
        let r = BattleEngine(catalog: model.catalog).fight(left: [FighterTemplate(type: pebble, catalog: model.catalog)],
                                                           right: [FighterTemplate(type: pebble, catalog: model.catalog)], seed: 3)
        model.celebrate(model.state.record(.battle(won: true, team: [pebble], result: r), catalog: model.catalog))
        XCTAssertEqual(model.progress.masteryLevel("pebble"), 1)
        XCTAssertTrue(model.toasts.contains { $0.title == "Pebble: Trained" })
    }

    func testYouCanLookAtSomeonesBinderBeforeOffering() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let found = await model.profile(of: "pixel_paws")
        let p = try XCTUnwrap(found)
        XCTAssertEqual(p.playerId, "pixel_paws")
        XCTAssertFalse(p.binder.isEmpty)
        let blank = await model.profile(of: "  ")
        XCTAssertNil(blank)
    }
}

@MainActor
final class SafetyTests: XCTestCase {
    func testBlockingHidesTheirOffers() async {
        let model = AppModel(directory: tempDir(), demo: true)
        let from = model.offers.waiting.first!.from
        await model.block(from)
        XCTAssertFalse(model.offers.waiting.contains { $0.from == from })
        await model.report(from, reason: .scam)
        XCTAssertTrue(model.toasts.contains { $0.title == "Report sent" })
    }

    func testRefusalsReadLikeEnglish() {
        let model = AppModel(directory: tempDir(), demo: true)
        XCTAssertEqual(model.describe(APIError.rejected(status: 400, code: "NOTE_NOT_ALLOWED")),
                       "Notes can't have links, emails, phone numbers or @handles.")
        XCTAssertEqual(model.describe(APIError.rejected(status: 409, code: "WEIRD_THING")), "Refused: weird thing.")
    }
}
