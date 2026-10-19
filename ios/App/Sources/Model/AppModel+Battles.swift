import SwiftUI
import EverythingFightsKit

extension AppModel {
    /// Fighters you own, rarest first.
    var ownedTypes: [FighterType] {
        catalog.types.filter { (state.ownedUnits[$0.id] ?? 0) > 0 }.sorted { $0.tier > $1.tier }
    }

    func battle(team: [FighterType], opponentSeed: String) -> (opponents: [FighterTemplate], result: BattleEngine.Result) {
        let mine = team.map { FighterTemplate(type: $0, catalog: catalog) }
        let foes = Opponents.team(seed: opponentSeed, size: mine.count, catalog: catalog)
        let result = BattleEngine(catalog: catalog).fight(left: mine, right: foes, seed: SeededRandom.fnv1a(opponentSeed))
        return (foes, result)
    }

    /// Call when a quick fight finishes playing. Returns the XP it earned.
    @discardableResult
    func recordBattle(team: [FighterType], result: BattleEngine.Result) -> Int {
        let rewards = state.record(.battle(won: result.winner == .left, team: team, result: result), catalog: catalog)
        celebrate(rewards)
        save()
        return xpIn(rewards)
    }

    // MARK: gauntlet

    var gauntlet: GauntletRun? { state.gauntlet }

    func startGauntlet() {
        state.gauntlet = GauntletRun(seed: "\(utcDayKey(Date()))-\(UUID().uuidString.prefix(8))")
        save()
    }

    func endGauntlet() {
        state.gauntlet = nil
        save()
    }

    /// Runs the current floor. Nothing's saved until `recordGauntlet`.
    func gauntletFight(team: [FighterType]) -> (opponents: [FighterTemplate], result: BattleEngine.Result)? {
        guard let run = state.gauntlet, !run.over else { return nil }
        let mine = team.map { FighterTemplate(type: $0, catalog: catalog) }
        let foes = run.opponents(against: team, catalog: catalog)
        let result = BattleEngine(catalog: catalog).fight(left: mine, right: foes, seed: run.battleSeed())
        return (foes, result)
    }

    @discardableResult
    func recordGauntlet(team: [FighterType], result: BattleEngine.Result) -> Int {
        guard var run = state.gauntlet else { return 0 }
        let won = result.winner == .left
        var rewards = state.record(.battle(won: won, team: team, result: result), catalog: catalog)
        if let cleared = run.record(won: won) {
            rewards += state.record(.gauntletFloor(cleared), catalog: catalog)
        }
        state.gauntlet = run
        celebrate(rewards)
        save()
        return xpIn(rewards)
    }
}
