import Foundation

/// One guess from the image classifier, like "cat" or "coffee_mug".
public struct ClassifierLabel: Sendable, Equatable {
    public let identifier: String
    public let confidence: Double

    public init(_ identifier: String, _ confidence: Double) {
        self.identifier = identifier
        self.confidence = confidence
    }
}

public enum ScanOutcome: Sendable, Equatable {
    /// A supported type was recognized.
    case matched(FighterType, confidence: Double, label: String)
    /// Nothing matched well enough. Keeps the top guesses for the "hmm, not sure" message.
    case unknown(topLabels: [String])
    /// Looks like a person or a document. We don't make fighters out of those.
    case refused(reason: String)
}

/// Classifier guesses in, catalog fighter out. Has a confidence cutoff, an "unknown" result,
/// and refuses people and documents. No camera code, so it's easy to test.
public struct LabelMapper: Sendable {
    public let catalog: Catalog
    public let minConfidence: Double
    public let refuseConfidence: Double

    /// Labels that mean a person or private text. Never a fighter.
    public static let refusedLabels: Set<String> = [
        "person", "people", "adult", "child", "baby", "face", "portrait", "selfie", "crowd",
        "document", "text", "screenshot", "receipt", "id_card", "passport", "credit_card", "handwriting",
    ]

    public init(catalog: Catalog, minConfidence: Double = 0.30, refuseConfidence: Double = 0.40) {
        self.catalog = catalog
        self.minConfidence = minConfidence
        self.refuseConfidence = refuseConfidence
    }

    static func normalize(_ s: String) -> String {
        let lowered = s.lowercased()
        var out = ""
        var lastUnderscore = false
        for ch in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(ch) {
                out.unicodeScalars.append(ch)
                lastUnderscore = false
            } else if !lastUnderscore && !out.isEmpty {
                out.append("_")
                lastUnderscore = true
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        return out
    }

    /// 1.0 for an exact match, 0.8 if every word of the synonym is in the label
    /// ("acoustic_guitar" for "guitar"), else 0.
    static func matchStrength(label: String, synonym: String) -> Double {
        if label == synonym { return 1.0 }
        let labelWords = Set(label.split(separator: "_"))
        let synWords = synonym.split(separator: "_")
        if !synWords.isEmpty && synWords.allSatisfy({ labelWords.contains($0) }) { return 0.8 }
        return 0
    }

    public func map(_ labels: [ClassifierLabel]) -> ScanOutcome {
        let sorted = labels.sorted { $0.confidence > $1.confidence }

        for l in sorted where l.confidence >= refuseConfidence {
            let n = Self.normalize(l.identifier)
            if Self.refusedLabels.contains(n) || n.split(separator: "_").contains(where: { Self.refusedLabels.contains(String($0)) }) {
                return .refused(reason: "That looks like a person or a document. Fighters come from objects, not people or private text.")
            }
        }

        var best: (FighterType, Double, String)?
        for l in sorted where l.confidence >= minConfidence {
            let n = Self.normalize(l.identifier)
            for t in catalog.types {
                let strength = t.visionLabels.map { Self.matchStrength(label: n, synonym: $0) }.max() ?? 0
                guard strength > 0 else { continue }
                let score = l.confidence * strength
                if best == nil || score > best!.1 { best = (t, score, l.identifier) }
            }
        }
        if let (t, score, label) = best { return .matched(t, confidence: score, label: label) }
        return .unknown(topLabels: Array(sorted.prefix(3).map(\.identifier)))
    }
}
