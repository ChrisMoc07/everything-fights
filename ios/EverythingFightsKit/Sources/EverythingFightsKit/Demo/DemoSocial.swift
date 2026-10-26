import Foundation

// Demo trade offers, set bonuses and the arena season.
extension DemoData {
    public static func offers(now: Date = Date()) -> OfferInbox {
        let f = ISO8601DateFormatter.withFractions
        func at(_ hours: Double) -> String { f.string(from: now.addingTimeInterval(hours * 3600)) }
        func offer(_ id: Int, from: String, to: String, give: Stake, want: Stake, note: String, status: TradeOffer.Status, age: Double) -> TradeOffer {
            TradeOffer(id: id, from: from, to: to, give: give, want: want, note: note, status: status, createdAt: at(-age),
                       expiresAt: at(72 - age), resolvedAt: status == .open ? nil : at(-age / 2))
        }
        return OfferInbox(
            incoming: [
                offer(31, from: "pixel_paws", to: playerID, give: Stake(coins: 40, fighters: ["goldfish": 1]), want: Stake(fighters: ["cat": 1]),
                      note: "need a cat for my set 🙏", status: .open, age: 1),
                offer(29, from: "cone_zone", to: playerID, give: Stake(fighters: ["mailbox": 2]), want: Stake(fighters: ["parrot": 1]),
                      note: "", status: .open, age: 5),
                offer(22, from: "mugshot", to: playerID, give: Stake(coins: 15), want: Stake(fighters: ["mug": 1]),
                      note: "", status: .accepted, age: 30),
            ],
            outgoing: [
                offer(30, from: playerID, to: "fern_gully", give: Stake(fighters: ["pebble": 2, "pinecone": 1]), want: Stake(fighters: ["venus_flytrap": 1]),
                      note: "long shot", status: .open, age: 3),
                offer(18, from: playerID, to: "staple_god", give: Stake(coins: 60), want: Stake(fighters: ["guitar": 1]),
                      note: "", status: .declined, age: 50),
            ])
    }

    /// Set bonuses from the demo collection: one set done and claimable, the rest in progress.
    public static func setBonuses(catalog: Catalog, state: GameState) -> [SetBonus] {
        catalog.sets.map { set in
            let slots = catalog.types(in: set.id).map { SetBonus.Slot(id: $0.id, owned: (state.ownedUnits[$0.id] ?? 0) > 0) }
            let owned = slots.filter(\.owned).count
            return SetBonus(id: set.id, name: set.name, reward: set.reward ?? 0, fighters: slots, owned: owned, total: slots.count,
                            complete: owned == slots.count, claimed: false)
        }
    }

    public static func season(catalog: Catalog, now: Date = Date()) -> SeasonStatus? {
        guard let cfg = catalog.arena.season else { return nil }
        let n = max(cfg.number(at: now), 2)
        let f = ISO8601DateFormatter.withFractions
        func result(_ n: Int, rating: Int, fights: Int, claimed: Bool) -> SeasonResult {
            let league = catalog.arena.league(for: rating).id
            return SeasonResult(number: n, startsAt: f.string(from: cfg.ends(n - 1)), endsAt: f.string(from: cfg.ends(n)), rating: rating,
                                league: league, fights: fights, reward: cfg.rewards[league] ?? 0, eligible: fights >= cfg.minFights, claimed: claimed)
        }
        return SeasonStatus(current: result(n, rating: 1_318, fights: 9, claimed: false), last: result(n - 1, rating: 1_262, fights: 14, claimed: false),
                            minFights: cfg.minFights, rewards: cfg.rewards)
    }
}

extension DemoData {
    /// A made-up binder for any demo player, the same every time for the same name.
    public static func profile(_ player: String, catalog: Catalog) -> PlayerProfile {
        var rng = SeededRandom("demo-binder-\(player)")
        let picks = catalog.types.filter { _ in rng.next() % 3 == 0 }
        let binder = picks.map { PlayerProfile.Entry(id: $0.id, count: 1 + Int(rng.next() % 3)) }
            .sorted { (catalog.type($0.id)!.tier, $1.id) > (catalog.type($1.id)!.tier, $0.id) }
        let rating = opponents(catalog: catalog).first { $0.playerId == player }?.rating ?? 1_200
        return PlayerProfile(playerId: player, binder: binder, distinct: binder.count, units: binder.reduce(0) { $0 + $1.count },
                             completeSets: [], arena: .init(rating: rating, league: catalog.arena.league(for: rating).id,
                                                            wins: rating / 40, losses: rating / 70))
    }
}
