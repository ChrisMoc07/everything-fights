import Foundation

/// The fun words on a card: nickname, one personality line, names for its two moves.
/// Just words. What the moves actually do comes from the catalog.
public struct Flavor: Codable, Sendable, Equatable {
    public var nickname: String
    public var personality: String
    public var abilityNames: [String]
    public var source: String // "model" or "template"

    public init(nickname: String, personality: String, abilityNames: [String], source: String) {
        self.nickname = nickname
        self.personality = personality
        self.abilityNames = abilityNames
        self.source = source
    }
}

/// Something that writes flavor: the on-device model or the templates.
public protocol FlavorGenerating: Sendable {
    func flavor(for type: FighterType, seed: String) async throws -> Flavor
}
