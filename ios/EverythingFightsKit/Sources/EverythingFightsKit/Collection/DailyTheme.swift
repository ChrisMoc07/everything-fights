import Foundation

/// Today's featured set. Same for everyone, rotates daily.
public struct DailyTheme: Sendable {
    public static func set(on date: Date, catalog: Catalog, calendar: Calendar = Calendar(identifier: .gregorian)) -> FighterSet {
        var cal = calendar
        cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.ordinality(of: .day, in: .era, for: date) ?? 0
        return catalog.sets[day % catalog.sets.count]
    }
}
