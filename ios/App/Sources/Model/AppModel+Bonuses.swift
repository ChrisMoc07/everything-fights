import SwiftUI
import EverythingFightsKit

// One-off payouts: finished collection sets and arena seasons.
extension AppModel {
    func refreshSetBonuses() async {
        guard let api, token != nil else { return }
        if let s = try? await api.sets() { setBonuses = s }
    }

    func setBonus(_ id: String) -> SetBonus? { setBonuses.first { $0.id == id } }

    /// Returns the coins paid, or nil.
    @discardableResult
    func claim(_ set: SetBonus) async -> Int? {
        guard set.claimable else { return nil }
        if !isDemo {
            guard let api else { return nil }
            do {
                let r = try await api.claimSet(set.id)
                if r.replayed { return nil }
                me = try? await api.me()
            } catch {
                lastSyncMessage = describe(error)
                SoundPlayer.shared.play(.error)
                return nil
            }
        }
        setBonuses = setBonuses.map { $0.id == set.id ? $0.markedClaimed() : $0 }
        demoCredit(set.reward)
        payout(set.reward, from: "set-\(set.id)")
        SoundPlayer.shared.play(.levelUp)
        toast("\(set.name) complete", "+\(set.reward) coins", symbol: "square.grid.3x2.fill", color: Color(hex: "#E8A400"))
        return set.reward
    }

    func refreshSeason() async {
        guard let api, token != nil else { return }
        if let s = try? await api.season() { season = s }
    }

    @discardableResult
    func claimSeason() async -> Int? {
        guard let s = season, let last = s.last, last.claimable else { return nil }
        if !isDemo {
            guard let api else { return nil }
            do {
                _ = try await api.claimSeason()
                me = try? await api.me()
            } catch {
                arenaError = describe(error)
                SoundPlayer.shared.play(.error)
                return nil
            }
        }
        season = s.withLast(last.markedClaimed())
        demoCredit(last.reward)
        payout(last.reward, from: "season")
        SoundPlayer.shared.play(.levelUp)
        return last.reward
    }
}
