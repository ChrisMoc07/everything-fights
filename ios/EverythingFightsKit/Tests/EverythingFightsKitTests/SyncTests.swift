import XCTest
@testable import EverythingFightsKit

final class SyncTests: XCTestCase {
    var catalog: Catalog!
    var server: FakeServer!
    var syncer: Syncer!
    override func setUpWithError() throws {
        catalog = try Catalog.bundled()
        server = FakeServer()
        syncer = Syncer(api: APIClient(transport: server, token: "good-token"), catalog: catalog)
    }

    func newCard(_ type: String) -> PersonalCard {
        PersonalCard(typeID: type, flavor: TemplateFlavorGenerator().make(for: catalog.type(type)!, seed: type), photoFilename: nil)
    }

    func testScansAreClaimedAndHoldingsRefreshed() async throws {
        var s = GameState()
        s.recordScan(newCard("cactus"))
        s.recordScan(newCard("guitar"))
        let (out, report) = try await syncer.run(s)
        XCTAssertEqual(report.accepted, 2)
        XCTAssertTrue(out.cards.allSatisfy { $0.claim == .claimed })
        XCTAssertEqual(out.ownedUnits["cactus"], 1)
        XCTAssertEqual(out.coins, 500)
        XCTAssertNotNil(out.lastSync)
    }

    func testLostResponseThenRetryIssuesExactlyOnce() async throws {
        var s = GameState()
        s.recordScan(newCard("cactus"))
        server.loseResponses = 1                       // server applies it, phone never hears back
        let (afterFail, r1) = try await syncer.run(s)
        XCTAssertTrue(r1.stoppedOffline)
        XCTAssertEqual(afterFail.queued.count, 1, "still queued, same key")
        XCTAssertEqual(server.holdings["cactus_v1"], 1)

        let (done, r2) = try await syncer.run(afterFail)
        XCTAssertEqual(r2.accepted, 1)
        XCTAssertEqual(r2.replayed, 1, "the server recognized the retry")
        XCTAssertEqual(server.holdings["cactus_v1"], 1, "never issued twice")
        XCTAssertEqual(done.cards[0].claim, .claimed)
    }

    func testOfflineStopsInOrderAndKeepsEverything() async throws {
        var s = GameState()
        s.recordScan(newCard("mug"))
        s.recordScan(newCard("dog"))
        server.offline = true
        let (out, r) = try await syncer.run(s)
        XCTAssertTrue(r.stoppedOffline)
        XCTAssertEqual(r.sent, 1, "stops at the first failure so order is preserved")
        XCTAssertEqual(out.queued.count, 2)
        XCTAssertTrue(out.cards.allSatisfy { $0.claim == .pending })
    }

    func testRejectionsAreFinalAndShownOnTheCard() async throws {
        server.claimLimit = 1
        var s = GameState()
        s.recordScan(newCard("mug"))
        s.recordScan(newCard("dog"))
        let (out, r) = try await syncer.run(s)
        XCTAssertEqual(r.accepted, 1)
        XCTAssertEqual(r.rejected, 1)
        XCTAssertEqual(out.cards[1].claim, .rejected(reason: "SCAN_LIMIT_REACHED"))
        XCTAssertEqual(out.actions[1].status, .rejected(code: "SCAN_LIMIT_REACHED"))
        // the keepsake card is still kept
        XCTAssertEqual(out.cards.count, 2)
    }

    func testOfflineOrdersAreDraftsUntilConfirmed() async throws {
        var s = GameState()
        let draft = s.placeOrder(market: "cactus_v1", side: .buy, price: 20, quantity: 1, online: false)
        var (out, r) = try await syncer.run(s)
        XCTAssertEqual(r.sent, 0)
        XCTAssertEqual(server.count("POST", "/v1/orders"), 0, "drafts are never sent on their own")
        out.confirmDraft(draft.id)
        (out, r) = try await syncer.run(out)
        XCTAssertEqual(r.accepted, 1)
        XCTAssertEqual(server.count("POST", "/v1/orders"), 1)

        var s2 = GameState()
        let d2 = s2.placeOrder(market: "cactus_v1", side: .buy, price: 20, quantity: 1, online: false)
        s2.discardDraft(d2.id)
        XCTAssertTrue(s2.actions.isEmpty)
    }

    func testRetryWithChangedContentIsRefusedByTheServer() async throws {
        let api = APIClient(transport: server, token: "good-token")
        _ = try await api.placeOrder(market: "cactus_v1", side: .buy, price: 10, quantity: 1, key: "k1")
        do {
            _ = try await api.placeOrder(market: "cactus_v1", side: .buy, price: 11, quantity: 1, key: "k1")
            XCTFail("expected rejection")
        } catch let APIError.rejected(status, code) {
            XCTAssertEqual(status, 422)
            XCTAssertEqual(code, "REQUEST_KEY_REUSED")
        }
    }

    func testStateIsPersistedAfterEveryStepAndSurvivesARestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ef-\(UUID().uuidString)")
        let store = FileStore(directory: dir)
        var s = GameState()
        s.recordScan(newCard("mug"))
        s.recordScan(newCard("cat"))
        let saves = Counter()
        let (out, _) = try await syncer.run(s) { st in saves.n += 1; try store.save(st) }
        XCTAssertGreaterThanOrEqual(saves.n, 2)
        let loaded = try store.load()
        XCTAssertEqual(loaded.cards.map(\.id), out.cards.map(\.id))
        XCTAssertEqual(loaded.actions, out.actions)
        XCTAssertEqual(try FileStore(directory: dir.appendingPathComponent("nothing")).load(), GameState())
    }

    final class Counter: @unchecked Sendable { var n = 0 }
}

final class APIClientTests: XCTestCase {
    func testHeadersAndErrorMapping() async throws {
        let server = FakeServer()
        let api = APIClient(transport: server, token: "good-token")
        _ = try await api.placeOrder(market: "mug_v1", side: .sell, price: 5, quantity: 1, key: "abc")
        let sent = server.log.last!
        XCTAssertEqual(sent.headers["idempotency-key"], "abc")
        XCTAssertEqual(sent.headers["content-type"], "application/json")
        let body = try JSONSerialization.jsonObject(with: sent.body!) as! [String: Any]
        XCTAssertEqual(body["price"] as? Int, 5)
        XCTAssertNil(body["accountId"], "the account comes from the token, never the body")

        let anon = APIClient(transport: server, token: "wrong")
        do { _ = try await anon.me(); XCTFail() } catch { XCTAssertEqual(error as? APIError, .unauthorized) }

        do { _ = try await api.placeOrder(market: "mug_v1", side: .buy, price: 1000, quantity: 1, key: "big"); XCTFail() }
        catch let e as APIError { XCTAssertEqual(e, .rejected(status: 409, code: "INSUFFICIENT_COINS")); XCTAssertFalse(e.isRetryable) }

        server.offline = true
        do { _ = try await api.me(); XCTFail() } catch let e as APIError { XCTAssertTrue(e.isRetryable) }
    }

    /// The exact JSON shapes the TypeScript server returns.
    func testDecodesServerPayloads() throws {
        let me = """
        {"playerId":"alice","coins":{"owned":420,"reserved":36,"available":384},
         "holdings":[{"market":"cactus_v1","owned":2,"reserved":0,"available":2}],
         "openOrders":[{"id":"o1","market":"cactus_v1","side":"buy","price":12,"quantity":3,"remaining":3,"state":"open","seq":2}]}
        """
        let m = try JSONDecoder().decode(Me.self, from: Data(me.utf8))
        XCTAssertEqual(m.coins.available, 384)
        XCTAssertEqual(m.openOrders.first?.remaining, 3)
        let market = """
        {"market":"cactus_v1","bids":[{"price":12,"quantity":3,"orders":1}],"asks":[],"recentTrades":[{"id":"t1","seq":4,"price":40,"quantity":2}]}
        """
        let snap = try JSONDecoder().decode(MarketSnapshot.self, from: Data(market.utf8))
        XCTAssertEqual(snap.bestBid, 12)
        XCTAssertNil(snap.bestAsk)
        let order = #"{"seq":4,"orderId":"o2","orderState":"filled","filledQty":2,"remainingQty":0,"tradeIds":["t1"]}"#
        XCTAssertEqual(try JSONDecoder().decode(OrderResult.self, from: Data(order.utf8)).filledQty, 2)
    }
}
