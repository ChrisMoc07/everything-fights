import Foundation

/// How much you've fought with one fighter type. Purely cosmetic: it never changes stats.
public enum Mastery {
    public static let winXP = 3
    public static let lossXP = 1
    /// XP needed for each level. Level 0 is where everyone starts.
    public static let thresholds = [0, 3, 9, 20, 40, 75]
    public static let titles = ["Rookie", "Trained", "Seasoned", "Veteran", "Elite", "Master"]

    public static var maxLevel: Int { thresholds.count - 1 }

    public static func level(forXP xp: Int) -> Int {
        thresholds.lastIndex { xp >= $0 } ?? 0
    }

    public static func title(_ level: Int) -> String { titles[min(max(level, 0), maxLevel)] }

    /// Progress toward the next level, 0...1 (1 at max).
    public static func progress(forXP xp: Int) -> Double {
        let l = level(forXP: xp)
        guard l < maxLevel else { return 1 }
        return Double(xp - thresholds[l]) / Double(thresholds[l + 1] - thresholds[l])
    }

    /// Stars shown on the card: one per level, max five.
    public static func stars(forXP xp: Int) -> Int { level(forXP: xp) }
}
