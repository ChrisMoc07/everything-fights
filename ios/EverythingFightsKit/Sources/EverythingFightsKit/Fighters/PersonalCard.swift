import Foundation

/// Where a personal card stands with the exchange.
public enum ClaimStatus: Codable, Sendable, Equatable {
    case local                 // made on the phone, not sent yet
    case pending               // queued to send
    case claimed               // the server issued a tradable unit
    case rejected(reason: String)
}

/// Your photo and its personality. This never gets traded; only the unit it earned does.
public struct PersonalCard: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let typeID: String
    public var nickname: String
    public var personality: String
    public var abilityNames: [String]
    public var photoFilename: String?
    public let discoveredAt: Date
    public var city: String?
    public var claim: ClaimStatus
    public var flavorSource: String // "model" or "template"

    public init(id: UUID = UUID(), typeID: String, flavor: Flavor, photoFilename: String?, discoveredAt: Date = Date(), city: String? = nil) {
        self.id = id
        self.typeID = typeID
        self.nickname = flavor.nickname
        self.personality = flavor.personality
        self.abilityNames = flavor.abilityNames
        self.photoFilename = photoFilename
        self.discoveredAt = discoveredAt
        self.city = city
        self.claim = .local
        self.flavorSource = flavor.source
    }
}
