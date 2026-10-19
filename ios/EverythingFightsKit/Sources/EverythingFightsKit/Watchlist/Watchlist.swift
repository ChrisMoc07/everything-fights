import Foundation

/// "Tell me when cactus drops below 20." Fires once, then stays put until you reset it.
public struct PriceAlert: Codable, Sendable, Equatable, Identifiable {
    public enum Direction: String, Codable, Sendable, CaseIterable { case above, below }

    public let id: UUID
    public let typeID: String
    public let direction: Direction
    public let price: Int
    public var fired: Bool

    public init(id: UUID = UUID(), typeID: String, direction: Direction, price: Int, fired: Bool = false) {
        self.id = id
        self.typeID = typeID
        self.direction = direction
        self.price = price
        self.fired = fired
    }

    func hit(by last: Int) -> Bool { direction == .above ? last >= price : last <= price }
}

/// Fighters you're keeping an eye on, plus price alerts. Lives on the phone.
public struct Watchlist: Codable, Sendable, Equatable {
    public private(set) var typeIDs: [String] = []
    public private(set) var alerts: [PriceAlert] = []

    public init() {}

    public static let maxAlerts = 20

    public func contains(_ typeID: String) -> Bool { typeIDs.contains(typeID) }

    public mutating func toggle(_ typeID: String) {
        if let i = typeIDs.firstIndex(of: typeID) { typeIDs.remove(at: i) } else { typeIDs.append(typeID) }
    }

    /// Adds an alert (and watches the fighter). Returns nil if the price is silly or you have too many.
    @discardableResult
    public mutating func addAlert(typeID: String, direction: PriceAlert.Direction, price: Int) -> PriceAlert? {
        guard price > 0, alerts.count < Self.maxAlerts else { return nil }
        let a = PriceAlert(typeID: typeID, direction: direction, price: price)
        alerts.append(a)
        if !contains(typeID) { typeIDs.append(typeID) }
        return a
    }

    public mutating func removeAlert(_ id: UUID) { alerts.removeAll { $0.id == id } }

    public mutating func rearm(_ id: UUID) {
        if let i = alerts.firstIndex(where: { $0.id == id }) { alerts[i].fired = false }
    }

    public func alerts(for typeID: String) -> [PriceAlert] { alerts.filter { $0.typeID == typeID } }

    /// Checks fresh prices. Returns the alerts that just went off and marks them fired.
    public mutating func check(_ markets: [MarketSummary], catalog: Catalog) -> [PriceAlert] {
        var fired: [PriceAlert] = []
        for i in alerts.indices where !alerts[i].fired {
            guard let type = catalog.type(alerts[i].typeID),
                  let last = markets.first(where: { $0.market == catalog.market(for: type) })?.last else { continue }
            if alerts[i].hit(by: last) {
                alerts[i].fired = true
                fired.append(alerts[i])
            }
        }
        return fired
    }
}
