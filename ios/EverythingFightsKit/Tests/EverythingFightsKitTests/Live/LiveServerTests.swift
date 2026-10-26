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

    func testChartsMarketListAndLeaderboardAgainstTheRealServer() async throws {
        let run = UUID().uuidString.prefix(8).lowercased()
        let seller = try await client("sel_\(run)")
        let buyer = try await client("buy_\(run)")
        for i in 0..<2 { _ = try await seller.claimScan(fighterType: "kettle", claimId: "live-claim-\(run)-\(i)") }
        for (i, p) in [40, 55].enumerated() {
            _ = try await seller.placeOrder(market: "kettle_v1", side: .sell, price: p, quantity: 1, key: "s\(i)-\(run)")
            let b = try await buyer.placeOrder(market: "kettle_v1", side: .buy, price: p, quantity: 1, key: "b\(i)-\(run)")
            XCTAssertEqual(b.value.orderState, "filled")
        }

        let h = try await buyer.history("kettle_v1", bucket: 300, limit: 6)
        XCTAssertEqual(h.candles.last?.close, 55)
        XCTAssertGreaterThanOrEqual(h.candles.last?.high ?? 0, 55)
        XCTAssertGreaterThanOrEqual(h.candles.last?.volume ?? 0, 2)

        let overview = try await buyer.markets()
        XCTAssertEqual(overview.markets.count, catalog.types.count, "one row per catalog fighter")
        let kettle = try XCTUnwrap(overview.markets.first { $0.market == "kettle_v1" })
        XCTAssertEqual(kettle.last, 55)
        XCTAssertFalse(kettle.spark.isEmpty)

        let board = try await buyer.leaderboard(limit: 100)
        XCTAssertEqual(board.me?.playerId, "buy_\(run)")
        XCTAssertEqual(board.me?.units, 2)
        XCTAssertTrue(board.players.allSatisfy { !$0.playerId.hasPrefix("SYSTEM_") })
        XCTAssertEqual(board.players.map(\.rank), board.players.map(\.rank).sorted(), "ranks never go down the list")

        do {
            _ = try await buyer.history("kettle_v1", bucket: 7)
            XCTFail("expected rejection")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 400, code: "BAD_BUCKET"))
        }
    }

    /// The headline cross-language check: the TypeScript server runs a battle, and this Swift
    /// engine replays it from the seed to the identical event fingerprint.
    func testArenaFightRunsOnTheServerAndReplaysIdenticallyOnThePhone() async throws {
        let run = UUID().uuidString.prefix(8).lowercased()
        let alice = try await client("arena_a_\(run)")
        let bob = try await client("arena_b_\(run)")
        for (c, types) in [(alice, ["kettle", "cactus", "guitar"]), (bob, ["stapler", "cat"])] {
            for t in types { _ = try await c.claimScan(fighterType: t, claimId: "claim-\(run)-\(t)-\(types.count)") }
        }
        let defense = try await bob.setArenaDefense(["stapler", "cat"])
        XCTAssertTrue(defense.defenseValid)
        XCTAssertEqual(defense.rating, catalog.arena.startRating)

        let opponents = try await alice.arenaOpponents()
        let foe = try XCTUnwrap(opponents.first { $0.playerId == "arena_b_\(run)" })
        XCTAssertEqual(foe.team, ["stapler", "cat"])

        var verifiedFights = 0
        for i in 0..<5 {
            let key = "fight-\(run)-\(i)"
            let fight = try await alice.arenaFight(opponent: foe.playerId, team: ["kettle", "cactus", "guitar"], key: key)
            XCTAssertFalse(fight.replayed)
            let replay = try XCTUnwrap(ArenaReplay.replay(fight.value, catalog: catalog))
            XCTAssertTrue(replay.verified, "Swift replay of server battle \(fight.value.battleId) must match the server's fingerprint")
            let expectedResult = replay.result.winner == .left ? "win" : replay.result.winner == .right ? "loss" : "draw"
            XCTAssertEqual(fight.value.result, expectedResult)
            if replay.verified { verifiedFights += 1 }
            // retry after a lost answer: same battle, nothing applied twice
            let again = try await alice.arenaFight(opponent: foe.playerId, team: ["kettle", "cactus", "guitar"], key: key)
            XCTAssertTrue(again.replayed)
            XCTAssertEqual(again.value.battleId, fight.value.battleId)
        }
        XCTAssertEqual(verifiedFights, 5)

        let me = try await alice.arenaMe()
        let them = try await bob.arenaMe()
        XCTAssertEqual(me.wins + me.losses + me.draws, 5)
        XCTAssertEqual(me.rating + them.rating, 2 * catalog.arena.startRating, "Elo is zero-sum")
        XCTAssertEqual(me.recent.first?.role, "attack")
        XCTAssertEqual(them.recent.first?.role, "defense")
        XCTAssertEqual(me.league, catalog.arena.league(for: me.rating).id, "server and app agree on leagues")

        // the defender can replay the same battle from their side too
        let fromBob = try await bob.arenaBattle(me.recent[0].battleId)
        XCTAssertTrue(fromBob.isDefense, "the server says which side you were on")
        XCTAssertTrue(try XCTUnwrap(ArenaReplay.replay(fromBob, catalog: catalog)).verified)

        do {
            _ = try await alice.arenaFight(opponent: "arena_a_\(run)", team: ["kettle"], key: "self-\(run)")
            XCTFail("self fight must be refused")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 400, code: "SELF_FIGHT"))
        }
        let board = try await alice.arenaLeaderboard()
        XCTAssertEqual(board.leagues, catalog.arena.leagues)
    }

    func testDailyRewardAndActivityAgainstTheRealServer() async throws {
        let run = UUID().uuidString.prefix(8).lowercased()
        let me = try await client("daily_\(run)")
        let before = try await me.dailyStatus()
        XCTAssertFalse(before.claimedToday)
        XCTAssertEqual(before.cycle, catalog.dailyRewards, "server and app agree on the payouts")
        let claimed = try await me.claimDaily()
        XCTAssertTrue(claimed.value.claimedToday)
        let again = try await me.claimDaily()
        XCTAssertTrue(again.replayed, "a retry pays nothing more")
        let coins = try await me.me().coins.owned
        XCTAssertEqual(coins, 500 + before.todayAmount)
        let feed = try await me.activity()
        XCTAssertEqual(Set(feed.compactMap(\.source)), ["starter", "daily"])
        XCTAssertTrue(feed.allSatisfy { $0.date != nil })
    }

    func testTradeOfferSetBonusAndSeasonAgainstTheRealServer() async throws {
        let run = UUID().uuidString.prefix(8).lowercased()
        let alice = try await client("offer_a_\(run)")
        let bob = try await client("offer_b_\(run)")
        _ = try await alice.claimScan(fighterType: "mug", claimId: "mug1-\(run)")
        _ = try await alice.claimScan(fighterType: "mug", claimId: "mug2-\(run)")
        _ = try await bob.claimScan(fighterType: "cat", claimId: "cat1-\(run)")

        // alice offers two mugs and 25 coins for bob's cat
        let sent = try await alice.sendOffer(to: "offer_b_\(run)", give: Stake(coins: 25, fighters: ["mug": 2]),
                                             want: Stake(fighters: ["cat": 1]), note: "deal?", key: "offer-\(run)")
        XCTAssertEqual(sent.value.status, .open)
        let retried = try await alice.sendOffer(to: "offer_b_\(run)", give: Stake(coins: 25, fighters: ["mug": 2]),
                                                want: Stake(fighters: ["cat": 1]), note: "deal?", key: "offer-\(run)")
        XCTAssertTrue(retried.replayed)
        XCTAssertEqual(retried.value.id, sent.value.id)

        let inbox = try await bob.offers()
        XCTAssertEqual(inbox.waiting.map(\.id), [sent.value.id])
        let accepted = try await bob.acceptOffer(sent.value.id)
        XCTAssertEqual(accepted.value.status, .accepted)
        let again = try await bob.acceptOffer(sent.value.id)
        XCTAssertTrue(again.replayed)

        let bobMe = try await bob.me()
        XCTAssertEqual(bobMe.coins.owned, 525)
        XCTAssertEqual(bobMe.holdings.first { $0.market == "mug_v1" }?.owned, 2)
        XCTAssertNil(bobMe.holdings.first { $0.market == "cat_v1" })
        let feed = try await alice.activity()
        XCTAssertTrue(feed.contains { $0.kind == .swap && $0.with == "offer_b_\(run)" })

        // declined and canceled offers can't be accepted later
        let second = try await alice.sendOffer(to: "offer_b_\(run)", give: Stake(coins: 1), want: Stake(), key: "offer2-\(run)")
        _ = try await alice.cancelOffer(second.value.id)
        do {
            _ = try await bob.acceptOffer(second.value.id)
            XCTFail("canceled offers stay canceled")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 409, code: "OFFER_NOT_OPEN"))
        }

        // anyone can look at alice's binder before offering
        let binder = try await bob.player("offer_a_\(run)")
        XCTAssertEqual(binder.count(of: "cat"), 1)
        XCTAssertEqual(binder.count(of: "mug"), 0)

        // set bonus: alice now owns one cat; kitchen needs all six
        let sets = try await alice.sets()
        XCTAssertEqual(Set(sets.map(\.id)), Set(catalog.sets.map(\.id)))
        XCTAssertEqual(sets.first { $0.id == "animals" }?.owned, 1)
        do {
            _ = try await alice.claimSet("kitchen")
            XCTFail("incomplete set can't pay")
        } catch let e as APIError {
            XCTAssertEqual(e, .rejected(status: 409, code: "SET_INCOMPLETE"))
        }

        // season: same week number on both sides
        let season = try await alice.season()
        XCTAssertEqual(season.current?.number, catalog.arena.season!.number(at: Date()))
        XCTAssertEqual(season.minFights, catalog.arena.season!.minFights)
    }
}
