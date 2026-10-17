import XCTest
@testable import EverythingFightsKit

struct FakeModel: FlavorGenerating {
    let replies: [Flavor?]   // nil = throw
    let delay: Double
    let counter = Counter()
    final class Counter: @unchecked Sendable { var n = 0; let lock = NSLock()
        func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n - 1 } }
    struct Boom: Error {}
    func flavor(for type: FighterType, seed: String) async throws -> Flavor {
        let i = counter.next()
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
        guard i < replies.count, let f = replies[i] else { throw Boom() }
        return f
    }
}

final class FlavorTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }
    let good = Flavor(nickname: "Spiky Steve", personality: "Steve guards the windowsill.", abilityNames: ["Thorn Guard", "Prickle Sip"], source: "model")

    func testTemplatesAreDeterministicAndAlwaysPassTheGuard() {
        let gen = TemplateFlavorGenerator()
        let guardrail = TextGuard()
        for t in catalog.types {
            XCTAssertEqual(gen.make(for: t, seed: "abc"), gen.make(for: t, seed: "abc"))
            for s in 0..<150 {
                let f = gen.make(for: t, seed: "seed\(s)")
                XCTAssertEqual(guardrail.check(f, expectedMoves: 2), [], "\(t.id) \(f)")
            }
        }
    }

    func testGuardCatchesBadText() {
        let g = TextGuard()
        func problems(_ nick: String = "Ok", _ line: String = "Fine line.", _ moves: [String] = ["A", "B"]) -> [TextGuard.Problem] {
            g.check(Flavor(nickname: nick, personality: line, abilityNames: moves, source: "model"), expectedMoves: 2)
        }
        XCTAssertEqual(problems(), [])
        XCTAssertTrue(problems("shithead").contains(.blockedWord("shithead")))
        XCTAssertTrue(problems("Ok", "visit www.example.com now").contains(.link("personality")))
        XCTAssertTrue(problems("Ok", "call 5551234567").contains(.link("personality")))
        XCTAssertTrue(problems(String(repeating: "a", count: 40)).contains(.tooLong("nickname")))
        XCTAssertTrue(problems("Cool 🔥").contains(.badCharacters("nickname")))
        XCTAssertTrue(problems("Ok", "Fine.", ["Only one"]).contains(.wrongMoveCount))
        XCTAssertTrue(problems("").contains(.empty("nickname")))
    }

    func testUsesTheModelWhenItsAnswerIsClean() async {
        let src = ResilientFlavorSource(primary: FakeModel(replies: [good], delay: 0))
        let out = await src.flavor(for: catalog.type("cactus")!, seed: "x")
        XCTAssertEqual(out.flavor, good)
        XCTAssertEqual(out.attemptsUsed, 1)
    }

    func testRegeneratesOnceThenFallsBackToTemplates() async {
        var bad = good
        bad.nickname = "Damn www.spam.com"
        let src = ResilientFlavorSource(primary: FakeModel(replies: [bad, good], delay: 0))
        let out = await src.flavor(for: catalog.type("cactus")!, seed: "x")
        XCTAssertEqual(out.flavor, good, "second try was clean")
        XCTAssertEqual(out.rejected.count, 1)

        let src2 = ResilientFlavorSource(primary: FakeModel(replies: [bad, bad], delay: 0))
        let out2 = await src2.flavor(for: catalog.type("cactus")!, seed: "x")
        XCTAssertEqual(out2.flavor.source, "template")
    }

    func testFallsBackWhenTheModelFailsOrIsSlowOrMissing() async {
        let t = catalog.type("guitar")!
        let failing = await ResilientFlavorSource(primary: FakeModel(replies: [nil, nil], delay: 0)).flavor(for: t, seed: "s")
        XCTAssertEqual(failing.flavor.source, "template")
        let slow = await ResilientFlavorSource(primary: FakeModel(replies: [good, good], delay: 2), attempts: 1, timeout: 0.2).flavor(for: t, seed: "s")
        XCTAssertEqual(slow.flavor.source, "template")
        let none = await ResilientFlavorSource(primary: nil).flavor(for: t, seed: "s")
        XCTAssertEqual(none.flavor, TemplateFlavorGenerator().make(for: t, seed: "s"))
    }
}
