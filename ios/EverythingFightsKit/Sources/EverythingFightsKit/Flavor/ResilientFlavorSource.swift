import Foundation

/// Asks the on-device model a couple of times, checks each answer, and falls back to templates
/// if the model is missing, slow, or keeps writing junk.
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

/// Runs `work` with a time limit. nil if it times out or throws.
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
