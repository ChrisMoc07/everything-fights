import Foundation

/// How a payout is shown: a spark where you tapped, coins flying to your wallet, then the
/// number counting up. Layers are staggered so they read as one move, not one flash.
/// Numbers from "The reward moment is the product": 0 / 80 / 140 ms, kept short because
/// people tap through rewards.
public struct RewardCascade: Sendable, Equatable {
    /// Coins drawn in flight. More for bigger payouts, never a swarm.
    public let coins: Int
    public let sparkAt: Double
    public let fountainAt: Double
    public let countAt: Double
    /// Gap between one coin leaving and the next.
    public let stagger: Double
    /// Seconds each coin takes to reach the wallet.
    public let flight: Double
    /// Seconds the wallet number takes to count up.
    public let countDuration: Double
    /// 0...1, drives particle density and the wallet's bump.
    public let weight: Double

    public static let maxCoins = 18
    public static let minCoins = 3

    /// The plan for paying `amount` coins.
    public static func plan(amount: Int, reduceMotion: Bool = false) -> RewardCascade {
        let n = max(1, amount)
        // log scale: 20 coins → 5 in flight, 150 → 10, 1000 → 15
        let weight = min(1, log10(Double(n)) / 3.3)
        if reduceMotion {
            return RewardCascade(coins: 0, sparkAt: 0, fountainAt: 0, countAt: 0, stagger: 0, flight: 0, countDuration: 0.25, weight: weight)
        }
        let coins = min(maxCoins, max(minCoins, Int((Double(maxCoins) * weight).rounded())))
        return RewardCascade(coins: coins, sparkAt: 0, fountainAt: 0.08, countAt: 0.14, stagger: 0.035, flight: 0.55,
                             countDuration: 0.35 + 0.35 * weight, weight: weight)
    }

    /// When the last coin lands.
    public var lastLanding: Double { coins == 0 ? 0 : fountainAt + Double(coins - 1) * stagger + flight }

    /// The whole thing, start to finish.
    public var total: Double { max(lastLanding, countAt + countDuration) }

    /// When coin `i` leaves.
    public func launch(_ i: Int) -> Double { fountainAt + Double(i) * stagger }
}
