import SwiftUI
import EverythingFightsKit

extension AppModel {
    func refreshArena() async {
        guard let api, token != nil else { return }
        do {
            async let p = api.arenaMe()
            async let o = api.arenaOpponents()
            arena = try await p
            arenaOpponents = try await o
            arenaError = nil
        } catch {
            arenaError = describe(error)
        }
    }

    func refreshArenaBoard() async {
        guard let api else { return }
        if let b = try? await api.arenaLeaderboard() { arenaBoard = b }
    }

    func setDefense(_ team: [FighterType]) async {
        guard !team.isEmpty else { return }
        if isDemo { return }
        guard let api else { return }
        do {
            arena = try await api.setArenaDefense(team.map(\.id))
            Haptics.shared.success()
            SoundPlayer.shared.play(.shield)
        } catch {
            arenaError = describe(error)
            SoundPlayer.shared.play(.error)
        }
    }

    /// The server runs the fight; we rebuild it here from the seed.
    func arenaFight(opponent: ArenaOpponent, team: [FighterType]) async -> BattleView.Match? {
        let ids = team.map(\.id)
        let fight: ArenaFight
        if isDemo {
            fight = DemoData.arenaFight(opponent: opponent, team: ids, myRating: arena?.rating ?? catalog.arena.startRating,
                                        catalog: catalog, seed: UInt64.random(in: 1...UInt64.max))
        } else {
            guard let api, let sent = await sendFight(api, opponent: opponent.playerId, team: ids, key: ArenaReplay.newKey()) else { return nil }
            fight = sent
        }
        arenaError = nil
        return arenaMatch(for: fight, replayOnly: false)
    }

    // One retry with the same key. If the first try actually landed, the server just replays it.
    private func sendFight(_ api: APIClient, opponent: String, team: [String], key: String) async -> ArenaFight? {
        for attempt in 0..<2 {
            do {
                return try await api.arenaFight(opponent: opponent, team: team, key: key).value
            } catch let e as APIError where e.isRetryable && attempt == 0 {
                continue
            } catch {
                arenaError = describe(error)
                SoundPlayer.shared.play(.error)
                return nil
            }
        }
        return nil
    }

    /// A fight ready to play, from your side of it.
    func arenaMatch(for fight: ArenaFight, replayOnly: Bool) -> BattleView.Match? {
        guard let replay = ArenaReplay.replay(fight, catalog: catalog) else {
            arenaError = "That fight has fighters this version of the app doesn't know."
            return nil
        }
        let view = replay.perspective(isDefense: fight.isDefense)
        return BattleView.Match(kind: replayOnly ? .arenaReplay(fight, verified: replay.verified) : .arena(fight, verified: replay.verified),
                                team: view.mine.map(\.type), foes: view.foes, result: view.result)
    }

    /// Call when an Arena fight finishes playing. Returns the XP it earned.
    @discardableResult
    func recordArena(_ fight: ArenaFight, team: [FighterType], result: BattleEngine.Result) -> Int {
        var rewards = state.record(.battle(won: fight.won, team: team, result: result), catalog: catalog)
        rewards += state.record(.arena(won: fight.won, rating: fight.rating.after), catalog: catalog)
        celebrate(rewards)
        save()
        if isDemo, let p = arena {
            arena = DemoData.profile(p, after: fight, catalog: catalog)
        } else {
            Task { await refreshArena(); await refreshActivity() }
        }
        return xpIn(rewards)
    }
}

extension AppModel {
    /// Any fight you were in, by id, ready to watch again.
    func arenaReplay(battleId: Int) async -> BattleView.Match? {
        if let f = arena?.recent.first(where: { $0.battleId == battleId }) { return arenaMatch(for: f, replayOnly: true) }
        guard let api, let f = try? await api.arenaBattle(battleId) else { return nil }
        return arenaMatch(for: f, replayOnly: true)
    }
}
