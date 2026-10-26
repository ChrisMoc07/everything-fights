import SwiftUI
import EverythingFightsKit

extension AppModel {
    // MARK: daily reward

    func refreshDaily() async {
        guard let api, token != nil else { return }
        daily = try? await api.dailyStatus()
    }

    /// Returns the coins paid, or nil if nothing was paid.
    @discardableResult
    func claimDaily() async -> Int? {
        guard let current = daily, !current.claimedToday else { return nil }
        if isDemo {
            daily = DemoData.claimed(current)
            demoCredit(current.todayAmount)
        } else {
            guard let api else { return nil }
            do {
                let r = try await api.claimDaily()
                daily = r.value
                if r.replayed { return nil }
            } catch {
                lastSyncMessage = describe(error)
                SoundPlayer.shared.play(.error)
                return nil
            }
            me = try? await api.me()
            await refreshActivity()
        }
        payout(current.todayAmount, from: "daily")
        return current.todayAmount
    }

    // MARK: inbox

    func refreshActivity() async {
        guard let api, token != nil else { return }
        if let items = try? await api.activity() { activity = items }
    }

    private static let seenKey = "activitySeenAt"

    /// Things that happened since you last opened the inbox.
    var unreadActivity: Int {
        let seen = UserDefaults.standard.string(forKey: Self.seenKey) ?? ""
        return activity.filter { $0.at > seen }.count
    }

    func markActivitySeen() {
        guard let newest = activity.map(\.at).max() else { return }
        UserDefaults.standard.set(newest, forKey: Self.seenKey)
    }
}
