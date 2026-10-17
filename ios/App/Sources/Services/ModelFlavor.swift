import Foundation
import EverythingFightsKit

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, *)
@Generable
struct GeneratedFlavor {
    @Guide(description: "A short, playful nickname for this fighter. Two to four words. No emoji.")
    var nickname: String
    @Guide(description: "One friendly sentence of personality, under 120 characters. No emoji.")
    var personality: String
    @Guide(description: "Exactly two short names for the fighter's two special moves, in the order given. Each under 24 characters.")
    var moveNames: [String]
}

/// Writes card flavor with Apple's on-device language model. It only writes words: names and a
/// personality line. Stats, rarity and what each move does come from the catalog.
@available(iOS 26.0, *)
struct FoundationModelFlavor: FlavorGenerating {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    func flavor(for type: FighterType, seed: String) async throws -> Flavor {
        let session = LanguageModelSession(instructions: """
        You write short, family-friendly flavor text for a collectible game where everyday objects \
        become cartoon fighters. Be playful and kind. Never mention real people, brands, weapons, \
        or anything unsafe. Never use emoji.
        """)
        let moves = type.abilities.map { AbilitySpec.of($0).summary }
        let prompt = """
        Object: \(type.name). Element: \(type.element.rawValue). Fighting style: \(type.archetype.rawValue).
        Special move 1: \(moves[0])
        Special move 2: \(moves[1])
        """
        let response = try await session.respond(to: prompt, generating: GeneratedFlavor.self)
        let g = response.content
        return Flavor(nickname: g.nickname, personality: g.personality, abilityNames: g.moveNames, source: "model")
    }
}
#endif

enum FlavorFactory {
    /// The on-device model when this phone supports it and it's ready; otherwise nil (templates).
    static func primary() -> FlavorGenerating? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), FoundationModelFlavor.isAvailable { return FoundationModelFlavor() }
        #endif
        return nil
    }
}
