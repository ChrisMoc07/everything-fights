import SwiftUI
import EverythingFightsKit

extension AppModel {
    var progress: Progression { state.progress }
    var level: (level: Int, into: Int, needed: Int) { TrainerLevel.level(forXP: state.progress.xp) }
    var scanStreak: Int { state.progress.stats.liveScanStreak(on: Date()) }

    /// Today's quests, even if the day flipped while the app was open.
    var quests: [Quest] {
        state.progress.questDay == utcDayKey(Date()) ? state.progress.quests : DailyQuests.make(on: Date(), catalog: catalog)
    }

    func toast(_ title: String, _ detail: String?, symbol: String, color: Color) {
        toasts.append(Toast(title: title, detail: detail, symbol: symbol, color: color))
    }

    func celebrate(_ rewards: [Reward]) {
        for r in rewards {
            switch r {
            case .xp:
                continue // shown right where it was earned
            case let .levelUp(n):
                toast("Level \(n)", "Trainer level up", symbol: "arrow.up.circle.fill", color: Theme.accent)
                Haptics.shared.success()
                SoundPlayer.shared.play(.levelUp)
            case let .questComplete(q):
                toast("Quest complete", "\(q.title(catalog))  +\(q.rewardXP) XP", symbol: "checkmark.circle.fill", color: Theme.positive)
                SoundPlayer.shared.play(.questDone)
            case let .achievement(id):
                let a = Achievement.all.first { $0.id == id }
                toast(a?.title ?? id, a?.detail, symbol: a?.symbol ?? "rosette", color: Color(hex: "#E8A400"))
                Haptics.shared.success()
                SoundPlayer.shared.play(.questDone)
            case let .frameUnlocked(f):
                toast("New card frame", f.displayName, symbol: "rectangle.portrait.on.rectangle.portrait.angled.fill", color: Color(hex: "#8A5CF6"))
            case let .mastery(type, level):
                let u = Progression.unlocks(atMasteryLevel: level)
                let names = u.finishes.map { "\($0.displayName) finish" } + u.flares.map { "\($0.displayName) flare" }
                toast("\(type.name): \(Mastery.title(level))",
                      names.isEmpty ? "Mastery \(String(repeating: "★", count: level))" : "Unlocked: " + names.joined(separator: ", "),
                      symbol: "star.circle.fill", color: Theme.elementColor(type.element))
                SoundPlayer.shared.play(.questDone)
            }
        }
    }

    func xpIn(_ rewards: [Reward]) -> Int {
        rewards.reduce(0) { if case let .xp(n) = $1 { return $0 + n } else { return $0 } }
    }

    func dismissToast(_ id: UUID) { toasts.removeAll { $0.id == id } }

    /// The reveal just closed: now its quests and achievements can pop.
    func acknowledgeScanRewards() {
        celebrate(lastScanRewards)
        lastScanRewards = []
    }

    var scanXP: Int { xpIn(lastScanRewards) }

    /// Opened its page, so it isn't NEW any more.
    func markSeen(_ type: FighterType) {
        guard state.isNew(type.id) else { return }
        state.markSeen(type.id)
        save()
    }

    func setLook(_ look: CardLook, for type: FighterType) {
        state.progress.setLook(look, for: type.id)
        save()
    }

    func look(for type: FighterType) -> CardLook { state.progress.look(for: type.id) }

    func selectFrame(_ f: CardFrame) {
        state.progress.selectFrame(f)
        save()
    }

    func finishOnboarding() {
        state.onboarded = true
        save()
    }
}
