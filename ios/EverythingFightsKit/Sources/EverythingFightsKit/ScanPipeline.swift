import Foundation

public enum ScanResult: Sendable, Equatable {
    /// A new personal card. `isNewType` is true for a first discovery of that type.
    case card(PersonalCard, isNewType: Bool)
    case unknown(topLabels: [String])
    case refused(reason: String)
    case outOfScans
}

/// Everything between "the camera produced labels" and "a card is in the collection", with no
/// UI or camera code, so the whole flow is unit-tested.
public struct ScanPipeline: Sendable {
    public let catalog: Catalog
    public let mapper: LabelMapper
    public let flavor: ResilientFlavorSource

    public init(catalog: Catalog, flavor: ResilientFlavorSource) {
        self.catalog = catalog
        self.mapper = LabelMapper(catalog: catalog)
        self.flavor = flavor
    }

    /// - Parameters:
    ///   - labels: classifier output for the photo
    ///   - containsPeopleOrText: true if face/person/text detection fired; such photos are refused
    public func process(labels: [ClassifierLabel], containsPeopleOrText: Bool, photoFilename: String?,
                        state: GameState, now: Date = Date(), cardID: UUID = UUID()) async -> (ScanResult, GameState) {
        var s = state
        if containsPeopleOrText {
            return (.refused(reason: "That photo seems to show a person or readable text. Fighters only come from objects."), s)
        }
        let outcome = mapper.map(labels)
        switch outcome {
        case let .refused(reason):
            return (.refused(reason: reason), s)
        case let .unknown(top):
            return (.unknown(topLabels: top), s)
        case let .matched(type, _, _):
            // only successful scans use up the daily allowance
            guard s.allowance.use(on: now) else { return (.outOfScans, state) }
            let isNew = !s.cards.contains { $0.typeID == type.id }
            let out = await flavor.flavor(for: type, seed: cardID.uuidString)
            let card = PersonalCard(id: cardID, typeID: type.id, flavor: out.flavor, photoFilename: photoFilename, discoveredAt: now)
            s.recordScan(card)
            return (.card(s.cards.last!, isNewType: isNew), s)
        }
    }
}

/// Deterministic computer opponents for battles: the same seed always gives the same team.
public enum Opponents {
    public static func team(seed: String, size: Int, catalog: Catalog) -> [FighterTemplate] {
        var rng = SeededRandom("opponent:\(seed)")
        var picked: [FighterType] = []
        while picked.count < min(size, catalog.types.count) {
            let t = rng.pick(catalog.types)
            if !picked.contains(t) { picked.append(t) }
        }
        return picked.map { FighterTemplate(type: $0, catalog: catalog) }
    }
}
