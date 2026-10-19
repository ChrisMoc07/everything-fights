import Foundation

/// Checks model text before anyone sees it: length, characters, no links or contact info, and a
/// blocklist. It catches the obvious stuff, not everything. Anything that fails gets redone.
public struct TextGuard: Sendable {
    public var blocked: Set<String>
    public var maxNickname = 32
    public var maxPersonality = 140
    public var maxMove = 28

    /// Words that never go on a card. Short on purpose; grow it as needed.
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
