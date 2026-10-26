import Foundation

/// Trainer level. Unlocks looks, never power.
public enum TrainerLevel {
    /// XP needed to go from `level` to `level + 1`.
    public static func cost(of level: Int) -> Int { 100 + 50 * (level - 1) }

    public static func level(forXP xp: Int) -> (level: Int, into: Int, needed: Int) {
        var level = 1, left = max(0, xp)
        while left >= cost(of: level) { left -= cost(of: level); level += 1 }
        return (level, left, cost(of: level))
    }

    public enum XP {
        public static let scan = 20
        public static let newType = 40
        public static let win = 30
        public static let loss = 10
        public static let order = 10
        public static let gauntletFloor = 15
        public static let arenaWin = 25
        public static let swap = 25
    }
}
