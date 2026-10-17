import XCTest
@testable import EverythingFightsKit

/// End-to-end against the real TypeScript server over HTTP. Runs when EF_SERVER_URL is set
/// (CI starts a server with DEV_LOGIN=1); skipped otherwise.
final class LiveServerTests: XCTestCase {
    var base: URL!
    var catalog: Catalog!

    override func setUpWithError() throws {
        guard let s = ProcessInfo.processInfo.environment["EF_SERVER_URL"], let u = URL(string: s) else {
            throw XCTSkip("set EF_SERVER_URL to run against a live server")
        }
        base = u
        catalog = try Catalog.bundled()
    }

    func client(_ player: String) async throws -> APIClient {
        let anon = APIClient(transport: URLSessionTransport(baseURL: base))
        let login = try await anon.devLogin(playerId: player)
        return APIClient(transport: URLSessionTransport(baseURL: base), token: login.token)
    }

    func testScanClaimTradeAndRetryAgainstTheRealServer() async throws {
        let run = UUID().uuidString.prefix(8).lowercased()
        let alice = try await client("alice_\(run)")
        let bob = try await client("bob_\(run)")

        // 1. alice scans a guitar; the sync claims it on the server
        var state = GameState()
        let card = PersonalCard(typeID: "guitar", flavor: TemplateFlavorGenerator().make(for: catalog.type("guitar")!, seed: run), photoFilename: nil)
        state.recordScan(card)
        let syncer = Syncer(api: alice, catalog: catalog)
        let (synced, report) = try await syncer.run(state)
        XCTAssertEqual(report.accepted, 1)
        XCTAssertEqual(synced.cards[0].claim, .claimed)
        XCTAssertEqual(synced.ownedUnits["guitar"], 1)
        XCTAssertEqual(synced.coins, 500, "starter coins")

        // 2. the phone never heard back and sends the same claim again: the server replays it
        let (_, again) = try await syncer.run(state)
        XCTAssertEqual(again.replayed, 1)
        let me = try await alice.me()
        XCTAssertEqual(me.holdings.first { $0.market == "guitar_v1" }?.owned, 1, "still exactly one unit")

        // 3. alice lists it, bob buys it at the resting price
        let ask = try await alice.placeOrder(market: "guitar_v1", side: .sell, price: 70, quantity: 1, key: "ask-\(run)")
        XCTAssertEqual(ask.value.orderState, "open")
        let bid = try await bob.placeOrder(market: "guitar_v1", side: .buy, price: 80, quantity: 1, key: "bid-\(run)")
        XCTAssertEqual(bid.value.orderState, "filled")
        let bobMe = try await bob.me()
        XCTAssertEqual(bobMe.coins.owned, 430, "paid the resting price 70, not 80")

        // 4. alice's collection: she discovered a guitar but no longer owns one
        let after = try await syncer.run(synced).0
        var book = CollectionBook(catalog: catalog, cards: after.cards, ownedUnits: after.ownedUnits)
        book.applyServerHoldings([:])
        XCTAssertEqual(book.state(of: catalog.type("guitar")!), .discoveredNotOwned(cards: 1))
        XCTAssertEqual(after.ownedUnits["guitar"], 0)

        // 5. errors come back typed
        do {
            _ = try await bob.placeOrder(market: "guitar_v1", side: .buy, price: 100_000, quantity: 1, key: "big-\(run)")
            XCTFail("expected rejection")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 409, code: "INSUFFICIENT_COINS"))
        }
        let market = try await alice.market("guitar_v1")
        XCTAssertEqual(market.recentTrades.first?.price, 70)
    }
}
