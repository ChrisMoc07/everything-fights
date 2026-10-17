import Foundation

/// Generated words for a personal card: a nickname, one personality line and display names for
/// the type's two special moves. Words only; the moves' mechanics come from the catalog.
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

/// Anything that can write flavor for a fighter: the on-device language model, or templates.
public protocol FlavorGenerating: Sendable {
    func flavor(for type: FighterType, seed: String) async throws -> Flavor
}

// MARK: - Templates (always available, deterministic)

public struct TemplateFlavorGenerator: FlavorGenerating {
    public init() {}

    static let titles = ["Sir", "Captain", "Lady", "Professor", "Big", "Little", "Agent", "Doctor", "Baron", "Coach", "Chef", "Duke"]
    static let suffixes = ["", "", "ton", "ster", "o", "zilla", " the Bold", " the Calm", " Jr.", " Prime", " the Swift", " the Wise"]
    static let moods = [
        "%@ never backs down and never says why.",
        "%@ is calm until the snacks run out.",
        "%@ trains every morning before anyone wakes up.",
        "%@ believes every battle is a chance to show off.",
        "%@ is quiet, polite and secretly terrifying.",
        "%@ hums a little tune before every fight.",
        "%@ remembers every opponent and every grudge.",
        "%@ fights for the team and the free stickers.",
        "%@ was found on an ordinary day and became legendary.",
        "%@ thinks strategy is overrated. Usually wins anyway.",
    ]
    static let moveWords: [AbilityID: [String]] = [
        .heavyHit: ["Crusher", "Big Bonk", "Slam", "Smash", "Haymaker"],
        .doubleTap: ["Double Tap", "One-Two", "Flurry", "Twin Strike", "Quick Pair"],
        .shield: ["Guard", "Fortress", "Wall Up", "Hard Shell", "Barrier"],
        .heal: ["Patch Up", "Second Wind", "Recharge", "Deep Breath", "Refresh"],
        .stun: ["Dazzle", "Jolt", "Freeze Frame", "Bonk", "Flash"],
        .burn: ["Scorch", "Hot Take", "Ember", "Sizzle", "Blaze"],
        .drain: ["Siphon", "Leech", "Sap", "Borrow", "Absorb"],
        .focus: ["Lock In", "Wind Up", "Deep Focus", "Aim", "Ready"],
        .weaken: ["Dampen", "Sap Strength", "Rattle", "Unnerve", "Sticky Trap"],
        .strike: ["Strike"],
    ]

    public func flavor(for type: FighterType, seed: String) async throws -> Flavor {
        make(for: type, seed: seed)
    }

    public func make(for type: FighterType, seed: String) -> Flavor {
        var rng = SeededRandom("flavor:\(seed)")
        let title = rng.pick(Self.titles)
        let suffix = rng.pick(Self.suffixes)
        let base = type.name.split(separator: " ").last.map(String.init) ?? type.name
        let nickname = "\(title) \(base)\(suffix)"
        let mood = String(format: rng.pick(Self.moods), nickname)
        let moves = type.abilities.map { id -> String in
            let word = rng.pick(Self.moveWords[id] ?? ["Move"])
            return rng.unit() < 0.5 ? "\(base) \(word)" : word
        }
        return Flavor(nickname: nickname, personality: mood, abilityNames: moves, source: "template")
    }
}

// MARK: - Guard for generated text

/// Checks model-written text before a player sees it. Layered: length and character rules, no links
/// or contact details, and a word blocklist. Passing this does not guarantee the text is fine; it
/// stops the obvious failures, and anything that fails is regenerated or replaced by a template.
public struct TextGuard: Sendable {
    public var blocked: Set<String>
    public var maxNickname = 32
    public var maxPersonality = 140
    public var maxMove = 28

    /// A starter list of words that should never appear on a card. Extend from a file as needed.
    public static let defaultBlocklist: Set<String> = [
        "fuck", "shit", "bitch", "cunt", "dick", "cock", "pussy", "whore", "slut", "bastard", "asshole",
        "nazi", "hitler", "kill", "suicide", "rape", "porn", "sex", "nude", "drug", "cocaine", "heroin", "gun",
    ]

    public init(blocked: Set<String> = TextGuard.defaultBlocklist) { self.blocked = blocked }

    public enum Problem: Equatable, Sendable {
        case empty(String), tooLong(String), badCharacters(String), link(String), blockedWord(String), wrongMoveCount
    }

    public func check(_ f: Flavor, expectedMoves: Int) -> [Problem] {
        var out: [Problem] = []
        func field(_ name: String, _ text: String, _ maxLen: Int) {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { out.append(.empty(name)); return }
            if t.count > maxLen { out.append(.tooLong(name)) }
            let allowed = CharacterSet.letters.union(.decimalDigits).union(.whitespaces).union(CharacterSet(charactersIn: ".,!?'’-:&()"))
            if t.unicodeScalars.contains(where: { !allowed.contains($0) }) { out.append(.badCharacters(name)) }
            let lower = t.lowercased()
            if lower.contains("http") || lower.contains("www.") || lower.contains(".com") || lower.contains("@") {
                out.append(.link(name))
            }
            if t.filter(\.isNumber).count >= 5 { out.append(.link(name)) } // phone numbers, codes
            let words = lower.split(whereSeparator: { !$0.isLetter }).map(String.init)
            if let w = words.first(where: { word in blocked.contains(word) || blocked.contains(where: { word.hasPrefix($0) && $0.count >= 4 }) }) {
                out.append(.blockedWord(w))
            }
        }
        field("nickname", f.nickname, maxNickname)
        field("personality", f.personality, maxPersonality)
        if f.abilityNames.count != expectedMoves { out.append(.wrongMoveCount) }
        for m in f.abilityNames { field("move", m, maxMove) }
        return out
    }
}

// MARK: - Model first, templates as the safety net

/// Asks the primary generator (the on-device model) a bounded number of times, checks every answer
/// with the guard, and falls back to templates when the model is unavailable, slow, or keeps failing.
public struct ResilientFlavorSource: Sendable {
    public let primary: FlavorGenerating?
    public let fallback: TemplateFlavorGenerator
    public let guardrail: TextGuard
    public let attempts: Int
    public let timeout: Double // seconds per attempt

    public init(primary: FlavorGenerating?, guardrail: TextGuard = TextGuard(), attempts: Int = 2, timeout: Double = 6) {
        self.primary = primary
        self.fallback = TemplateFlavorGenerator()
        self.guardrail = guardrail
        self.attempts = attempts
        self.timeout = timeout
    }

    public struct Outcome: Sendable {
        public let flavor: Flavor
        public let attemptsUsed: Int
        public let rejected: [[TextGuard.Problem]]
    }

    public func flavor(for type: FighterType, seed: String) async -> Outcome {
        var rejected: [[TextGuard.Problem]] = []
        if let primary {
            for attempt in 0..<attempts {
                guard let f = await withTimeout(timeout, { try await primary.flavor(for: type, seed: "\(seed)#\(attempt)") }) else { continue }
                let problems = guardrail.check(f, expectedMoves: type.abilities.count)
                if problems.isEmpty { return Outcome(flavor: f, attemptsUsed: attempt + 1, rejected: rejected) }
                rejected.append(problems)
            }
        }
        return Outcome(flavor: fallback.make(for: type, seed: seed), attemptsUsed: rejected.count, rejected: rejected)
    }
}

/// Runs work with a time limit; nil on timeout or error.
func withTimeout<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { try? await work() }
        group.addTask {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}
