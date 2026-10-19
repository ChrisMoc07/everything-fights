import Foundation

public struct Quest: Codable, Sendable, Equatable, Identifiable {
    public enum Goal: Codable, Sendable, Equatable {
        case scanFromSet(String)
        case scanAny
        case winBattles
        case winWithElement(Element)
        case placeOrder
        case gauntletFloor
        case landCrits
    }

    public let id: String
    public let goal: Goal
    public let target: Int
    public let rewardXP: Int
    public var progress = 0

    public var done: Bool { progress >= target }

    public func title(_ catalog: Catalog) -> String {
        switch goal {
        case let .scanFromSet(s):
            let name = catalog.sets.first { $0.id == s }?.name ?? s
            return target == 1 ? "Find a fighter from \(name)" : "Find \(target) fighters from \(name)"
        case .scanAny: return "Scan \(target) objects"
        case .winBattles: return target == 1 ? "Win a battle" : "Win \(target) battles"
        case let .winWithElement(e): return "Win with a \(e.rawValue) fighter on your team"
        case .placeOrder: return "Place an order on the market"
        case .gauntletFloor: return "Reach floor \(target) in the Gauntlet"
        case .landCrits: return "Land \(target) critical hits"
        }
    }

    public var symbol: String {
        switch goal {
        case .scanFromSet, .scanAny: return "camera.viewfinder"
        case .winBattles: return "trophy.fill"
        case let .winWithElement(e): return ElementStyle.symbol(e)
        case .placeOrder: return "chart.line.uptrend.xyaxis"
        case .gauntletFloor: return "flag.checkered"
        case .landCrits: return "burst.fill"
        }
    }
}

/// Three quests a day, the same for everyone, picked from the date.
public enum DailyQuests {
    public static func make(on date: Date, catalog: Catalog) -> [Quest] {
        let day = utcDayKey(date)
        var rng = SeededRandom("quests:\(day)")
        let theme = DailyTheme.set(on: date, catalog: catalog)
        let rotating: [(Quest.Goal, Int, Int)] = [
            (.winWithElement(rng.pick(Element.allCases)), 1, 60),
            (.placeOrder, 1, 50),
            (.scanAny, 3, 60),
            (.gauntletFloor, 3, 80),
            (.landCrits, 3, 60),
        ]
        let pick = rotating[Int(rng.next() % UInt64(rotating.count))]
        return [
            Quest(id: "\(day)-theme", goal: .scanFromSet(theme.id), target: 1, rewardXP: 60),
            Quest(id: "\(day)-wins", goal: .winBattles, target: 2, rewardXP: 50),
            Quest(id: "\(day)-bonus", goal: pick.0, target: pick.1, rewardXP: pick.2),
        ]
    }
}
