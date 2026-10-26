import Foundation

/// A full fake game for screenshots and "-demo" mode. Same input, same demo, every time.
public enum DemoData {
    public static let playerID = "demo_player"
    /// Every tier but legendary, so there's still a glowing empty slot to show off.
    public static let foundTypes = [
        "mug", "spoon", "toaster", "kettle", "frying_pan", "blender",
        "stapler", "keyboard", "lamp", "pencil", "headphones",
        "cactus", "pebble", "pinecone", "sunflower",
        "cat", "dog", "parrot",
        "bicycle", "traffic_cone", "skateboard",
    ]

    public static func state(catalog: Catalog, now: Date = Date()) -> GameState {
        var s = GameState()
        s.playerID = playerID
        s.onboarded = true
        s.coins = 1_284
        let gen = TemplateFlavorGenerator()
        let found = foundTypes.compactMap { catalog.type($0) }
        for (i, t) in found.enumerated() {
            var card = PersonalCard(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", i))!,
                                    typeID: t.id, flavor: gen.make(for: t, seed: "demo-\(t.id)"), photoFilename: nil,
                                    discoveredAt: now.addingTimeInterval(-Double(found.count - i) * 7_200))
            card.claim = .claimed
            s.cards.append(card)
            s.ownedUnits[t.id] = 1 + i % 3
        }
        var p = Progression()
        p.xp = 2_150
        p.stats.scans = 34
        p.stats.battlesPlayed = 41
        p.stats.battlesWon = 27
        p.stats.currentWinStreak = 3
        p.stats.bestWinStreak = 6
        p.stats.knockouts = 58
        p.stats.crits = 19
        p.stats.ordersPlaced = 9
        p.stats.gauntletBest = 6
        p.stats.scanStreak = 4
        p.stats.bestScanStreak = 6
        p.stats.lastScanDay = utcDayNumber(now)
        p.stats.arenaWins = 12
        p.stats.arenaBestRating = 1_318
        p.refreshQuests(on: now, catalog: catalog)
        if p.quests.count == 3 {
            p.quests[0].progress = p.quests[0].target
            p.quests[1].progress = 1
        }
        let book = CollectionBook(catalog: catalog, cards: s.cards, ownedUnits: s.ownedUnits)
        for a in Achievement.all where a.isMet(p.stats, book) { p.achievements[a.id] = now.addingTimeInterval(-86_400) }
        p.selectFrame(.aurora)
        p.mastery = ["cactus": 44, "parrot": 23, "toaster": 12, "cat": 6, "mug": 3]
        p.looks = ["cactus": CardLook(finish: .prism, flare: .orbit), "parrot": CardLook(finish: .foil, flare: .glimmer)]
        s.progress = p
        // two fresh finds still wear their NEW tag
        s.seenTypes = Set(found.map(\.id)).subtracting(["headphones", "skateboard"])
        s.lastSync = now
        return s
    }

    /// Market prices that move a little around each fighter's catalog value.
    public static func overview(catalog: Catalog) -> MarketsOverview {
        MarketsOverview(markets: catalog.types.map { t in
            var rng = SeededRandom("demo-market-\(t.id)")
            let spark = walk(start: t.catalogValue, steps: 24, rng: &rng)
            let last = spark.last!
            let first = spark.first!
            return MarketSummary(market: catalog.market(for: t), last: last, change24h: Double(last - first) / Double(first),
                                 volume24h: Int(rng.next() % 40) + 3, bestBid: max(1, last - 1 - Int(rng.next() % 3)),
                                 bestAsk: last + 1 + Int(rng.next() % 3), spark: spark)
        })
    }

    public static func history(market: String, catalog: Catalog, bucket: Int = 3600, limit: Int = 48, now: Date = Date()) -> PriceHistory {
        let typeID = market.components(separatedBy: "_v").first ?? market
        let base = catalog.type(typeID)?.catalogValue ?? 20
        var rng = SeededRandom("demo-history-\(market)-\(bucket)")
        let closes = walk(start: base, steps: limit, rng: &rng)
        let end = Int(now.timeIntervalSince1970) / bucket * bucket
        var prev = closes[0]
        let candles = closes.enumerated().map { i, c -> Candle in
            let hi = max(prev, c) + Int(rng.next() % 3)
            let lo = max(1, min(prev, c) - Int(rng.next() % 3))
            defer { prev = c }
            return Candle(t: end - (limit - 1 - i) * bucket, open: prev, high: hi, low: lo, close: c,
                          volume: Int(rng.next() % 12) + 1, trades: Int(rng.next() % 6) + 1)
        }
        return PriceHistory(market: market, bucket: bucket, candles: candles)
    }

    static func walk(start: Int, steps: Int, rng: inout SeededRandom) -> [Int] {
        var v = Double(start)
        return (0..<steps).map { _ in
            v = max(1, v * (1 + (rng.unit() - 0.48) * 0.08))
            return Int(v.rounded())
        }
    }

    public static let arenaTeam = ["kettle", "cactus", "skateboard"]

    public static func arenaProfile(catalog: Catalog) -> ArenaProfile {
        let opps = opponents(catalog: catalog)
        var rating = 1_250
        var fights: [ArenaFight] = []
        for i in 0..<8 {
            let o = opps[i % opps.count]
            let defense = i % 3 == 1
            let f = fight(attacker: defense ? o.team : arenaTeam, defender: defense ? arenaTeam : o.team, viewerIsAttacker: !defense,
                          opponent: o.playerId, myRating: rating, theirRating: o.rating, seed: UInt64(77_000 + i), catalog: catalog)
            rating = f.rating.after
            fights.append(f)
        }
        let wins = fights.filter { $0.result == "win" }.count
        return ArenaProfile(playerId: playerID, rating: rating, league: catalog.arena.league(for: rating).id, rank: 7, wins: 23 + wins,
                            losses: 15 + fights.count - wins, draws: 1, defense: arenaTeam, defenseValid: true, fightsLeftToday: 14,
                            recent: fights.reversed())
    }

    /// A real battle from one player's point of view.
    static func fight(attacker: [String], defender: [String], viewerIsAttacker: Bool, opponent: String, myRating: Int, theirRating: Int,
                      seed: UInt64, catalog: Catalog) -> ArenaFight {
        let a = attacker.compactMap { catalog.type($0) }.map { FighterTemplate(type: $0, catalog: catalog) }
        let d = defender.compactMap { catalog.type($0) }.map { FighterTemplate(type: $0, catalog: catalog) }
        let r = BattleEngine(catalog: catalog).fight(left: a, right: d, seed: seed)
        let attackerScore = r.winner == .left ? 1.0 : (r.winner == .right ? 0.0 : 0.5)
        let myScore = viewerIsAttacker ? attackerScore : 1 - attackerScore
        let delta = Elo.delta(myRating, vs: theirRating, score: myScore, k: catalog.arena.kFactor)
        return ArenaFight(battleId: Int(seed % 100_000), opponent: opponent, seed: String(seed), attackerTeam: attacker, defenderTeam: defender,
                          result: myScore == 1 ? "win" : (myScore == 0 ? "loss" : "draw"), rounds: r.rounds, eventsHash: r.eventsHash,
                          rating: RatingChange(before: myRating, after: myRating + delta, delta: delta),
                          opponentRating: RatingChange(before: theirRating, after: theirRating - delta, delta: -delta),
                          fightsLeftToday: nil, role: viewerIsAttacker ? "attack" : "defense", at: nil)
    }

    public static func opponents(catalog: Catalog) -> [ArenaOpponent] {
        let rows: [(String, Int, [String])] = [
            ("pixel_paws", 1_342, ["cat", "toaster", "lamp"]),
            ("mugshot", 1_296, ["mug", "kettle"]),
            ("cone_zone", 1_401, ["traffic_cone", "bicycle", "parrot"]),
            ("fern_gully", 1_264, ["venus_flytrap", "pinecone", "cactus"]),
            ("staple_god", 1_355, ["stapler", "keyboard", "pencil"]),
        ]
        return rows.map { name, rating, team in
            ArenaOpponent(playerId: name, rating: rating, league: catalog.arena.league(for: rating).id, team: team, wins: rating / 40, losses: rating / 70,
                          onWin: Elo.delta(1_300, vs: rating, score: 1, k: catalog.arena.kFactor),
                          onLoss: Elo.delta(1_300, vs: rating, score: 0, k: catalog.arena.kFactor))
        }
    }

    public static func arenaLeaderboard(catalog: Catalog) -> ArenaLeaderboard {
        let names = ["prism_queen", "steelheart", "cone_zone", "kettle_king", "staple_god", "pixel_paws", playerID, "mugshot", "fern_gully", "lil_spoon"]
        let ratings = [1_812, 1_640, 1_401, 1_377, 1_355, 1_342, 1_318, 1_296, 1_264, 1_190]
        return ArenaLeaderboard(players: zip(names, ratings).enumerated().map { i, nr in
            ArenaLeader(rank: i + 1, playerId: nr.0, rating: nr.1, league: catalog.arena.league(for: nr.1).id, wins: nr.1 / 35, losses: nr.1 / 80)
        }, leagues: catalog.arena.leagues)
    }

    public static func leaderboard() -> Leaderboard {
        let names = ["prism_queen", "kettle_king", playerID, "steelheart", "pixel_paws", "cone_zone"]
        let rows = names.enumerated().map { i, n in LeaderRow(rank: i + 1, playerId: n, fighters: 28 - i * 2, units: 60 - i * 7) }
        return Leaderboard(players: rows, me: rows[2])
    }

    public static func me(catalog: Catalog, state: GameState) -> Me {
        Me(playerId: playerID, coins: CoinBalance(owned: state.coins ?? 0, reserved: 120, available: (state.coins ?? 0) - 120),
           holdings: state.ownedUnits.sorted { $0.key < $1.key }.map { id, n in
               Holding(market: "\(id)_v\(catalog.gameplayVersion)", owned: n, reserved: 0, available: n)
           },
           openOrders: [OrderInfo(id: "ord-demo-1", market: "parrot_v\(catalog.gameplayVersion)", side: "buy", price: 118, quantity: 1,
                                  remaining: 1, state: "open", seq: 41)])
    }

    /// A believable order book around the demo price.
    public static func snapshot(market: String, catalog: Catalog) -> MarketSnapshot {
        let summary = overview(catalog: catalog).markets.first { $0.market == market }
        let bid = summary?.bestBid ?? 10, ask = summary?.bestAsk ?? 12
        var rng = SeededRandom("demo-book-\(market)")
        var b = bid, a = ask
        var bids: [PriceLevel] = [], asks: [PriceLevel] = []
        for _ in 0..<6 where b >= 1 {
            bids.append(PriceLevel(price: b, quantity: 1 + Int(rng.next() % 6), orders: 1 + Int(rng.next() % 3)))
            b -= 1 + Int(rng.next() % 2)
        }
        for _ in 0..<6 {
            asks.append(PriceLevel(price: a, quantity: 1 + Int(rng.next() % 6), orders: 1 + Int(rng.next() % 3)))
            a += 1 + Int(rng.next() % 2)
        }
        let trades = (0..<8).map { i in PublicTrade(id: "t\(i)", seq: 100 - i, price: bid + Int(rng.next() % UInt64(max(1, ask - bid + 1))), quantity: 1 + Int(rng.next() % 3)) }
        return MarketSnapshot(market: market, bids: bids, asks: asks, recentTrades: trades)
    }

    /// A real Arena fight, run on the phone because demo mode has no server.
    public static func arenaFight(opponent: ArenaOpponent, team: [String], myRating: Int, catalog: Catalog, seed: UInt64) -> ArenaFight {
        fight(attacker: team, defender: opponent.team, viewerIsAttacker: true, opponent: opponent.playerId, myRating: myRating,
              theirRating: opponent.rating, seed: seed, catalog: catalog)
    }

    /// Your profile after one more fight.
    public static func profile(_ p: ArenaProfile, after f: ArenaFight, catalog: Catalog) -> ArenaProfile {
        ArenaProfile(playerId: p.playerId, rating: f.rating.after, league: catalog.arena.league(for: f.rating.after).id, rank: p.rank,
                     wins: p.wins + (f.result == "win" ? 1 : 0), losses: p.losses + (f.result == "loss" ? 1 : 0),
                     draws: p.draws + (f.result == "draw" ? 1 : 0), defense: p.defense, defenseValid: p.defenseValid,
                     fightsLeftToday: max(0, p.fightsLeftToday - 1), recent: Array(([f] + p.recent).prefix(20)))
    }

    public static func dailyStatus(catalog: Catalog, now: Date = Date()) -> DailyStatus {
        let day = utcDayKey(now)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let reset = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        return DailyStatus(day: day, claimedToday: false, streak: 3, todayAmount: catalog.dailyRewards[3], cycle: catalog.dailyRewards,
                           cycleIndex: 3, nextResetAt: ISO8601DateFormatter().string(from: reset))
    }

    /// The same status after claiming today.
    public static func claimed(_ s: DailyStatus) -> DailyStatus {
        DailyStatus(day: s.day, claimedToday: true, streak: s.streak + 1, todayAmount: s.todayAmount, cycle: s.cycle,
                    cycleIndex: s.cycleIndex, nextResetAt: s.nextResetAt)
    }

    public static func activity(catalog: Catalog, now: Date = Date()) -> [ActivityItem] {
        let f = ISO8601DateFormatter()
        func ago(_ minutes: Double) -> String { f.string(from: now.addingTimeInterval(-minutes * 60)) }
        let v = catalog.gameplayVersion
        return [
            ActivityItem(id: "a1", at: ago(4), kind: .arena, role: "defense", opponent: "pixel_paws", result: "win", delta: 14, battleId: 77001),
            ActivityItem(id: "s1", at: ago(20), kind: .swap, with: "mugshot", gave: Stake(fighters: ["mug": 1]), got: Stake(coins: 15)),
            ActivityItem(id: "t1", at: ago(31), kind: .trade, side: "sell", market: "toaster_v\(v)", price: 18, quantity: 1),
            ActivityItem(id: "r1", at: ago(95), kind: .reward, market: "parrot_v\(v)", source: "scan", units: 1),
            ActivityItem(id: "a2", at: ago(140), kind: .arena, role: "attack", opponent: "cone_zone", result: "loss", delta: -17, battleId: 77002),
            ActivityItem(id: "t2", at: ago(300), kind: .trade, side: "buy", market: "headphones_v\(v)", price: 64, quantity: 1),
            ActivityItem(id: "r2", at: ago(1_440), kind: .reward, source: "daily", coins: catalog.dailyRewards[2]),
            ActivityItem(id: "a3", at: ago(1_500), kind: .arena, role: "defense", opponent: "staple_god", result: "loss", delta: -12, battleId: 77003),
            ActivityItem(id: "r3", at: ago(10_000), kind: .reward, source: "starter", coins: 500),
        ]
    }
}
