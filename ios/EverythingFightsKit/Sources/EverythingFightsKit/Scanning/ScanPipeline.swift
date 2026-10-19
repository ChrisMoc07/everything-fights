import Foundation

public enum ScanResult: Sendable, Equatable {
    /// A new personal card. `isNewType` is true for a first discovery of that type.
    case card(PersonalCard, isNewType: Bool)
    case unknown(topLabels: [String])
    case refused(reason: String)
    case outOfScans
}

/// Everything from "the classifier said cactus" to "there's a cactus card in your collection".
/// No UI or camera here, so the whole flow is tested.
public struct ScanPipeline: Sendable {
    public let catalog: Catalog
    public let mapper: LabelMapper
    public let flavor: ResilientFlavorSource

    public init(catalog: Catalog, flavor: ResilientFlavorSource) {
        self.catalog = catalog
        self.mapper = LabelMapper(catalog: catalog)
        self.flavor = flavor
    }

    /// `containsPeopleOrText` comes from face/person/text detection. Those photos are refused.
    public func process(labels: [ClassifierLabel], containsPeopleOrText: Bool, photoFilename: String?,
                        state: GameState, now: Date = Date(), cardID: UUID = UUID()) async -> (ScanResult, GameState) {
        let (r, s, _) = await processWithRewards(labels: labels, containsPeopleOrText: containsPeopleOrText,
                                                 photoFilename: photoFilename, state: state, now: now, cardID: cardID)
        return (r, s)
    }

    /// Same as `process`, plus what the find earned (XP, quests, achievements).
    public func processWithRewards(labels: [ClassifierLabel], containsPeopleOrText: Bool, photoFilename: String?,
                                   state: GameState, now: Date = Date(), cardID: UUID = UUID()) async -> (ScanResult, GameState, [Reward]) {
        var s = state
        if containsPeopleOrText {
            return (.refused(reason: "That photo seems to show a person or readable text. Fighters only come from objects."), s, [])
        }
        let outcome = mapper.map(labels)
        switch outcome {
        case let .refused(reason):
            return (.refused(reason: reason), s, [])
        case let .unknown(top):
            return (.unknown(topLabels: top), s, [])
        case let .matched(type, _, _):
            // only successful scans use up the daily allowance
            guard s.allowance.use(on: now) else { return (.outOfScans, state, []) }
            let isNew = !s.cards.contains { $0.typeID == type.id }
            let out = await flavor.flavor(for: type, seed: cardID.uuidString)
            let card = PersonalCard(id: cardID, typeID: type.id, flavor: out.flavor, photoFilename: photoFilename, discoveredAt: now)
            s.recordScan(card)
            let rewards = s.record(.scanned(type, isNewType: isNew), catalog: catalog, on: now)
            return (.card(s.cards.last!, isNewType: isNew), s, rewards)
        }
    }
}
