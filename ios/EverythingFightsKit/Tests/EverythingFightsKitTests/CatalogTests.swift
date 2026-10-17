import XCTest
@testable import EverythingFightsKit

final class CatalogTests: XCTestCase {
    func testBundledCatalogIsValid() throws {
        let c = try Catalog.bundled()
        XCTAssertEqual(c.validate(), [])
        XCTAssertEqual(c.types.count, 30)
        XCTAssertEqual(c.sets.count, 5)
    }

    /// The app's copy must be byte-for-byte the shared catalog the server uses.
    func testBundledCopyMatchesSharedCatalog() throws {
        let repoCatalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("catalog/catalog.json")
        try XCTSkipIf(!FileManager.default.fileExists(atPath: repoCatalog.path), "repo catalog not available in this environment")
        let ours = try Data(contentsOf: try XCTUnwrap(EverythingFightsKitResources.catalogURL()))
        XCTAssertEqual(ours, try Data(contentsOf: repoCatalog), "run: cp catalog/catalog.json ios/EverythingFightsKit/Sources/EverythingFightsKit/Resources/")
    }

    func testEveryTypeHasAMarketAndEveryArchetypeTheSameBudget() throws {
        let c = try Catalog.bundled()
        for t in c.types { XCTAssertEqual(c.market(for: t), "\(t.id)_v1") }
        for a in Archetype.allCases { XCTAssertEqual(c.stats(for: a).budget, 100) }
    }

    func testRarityTiersCoverTheBook() throws {
        let c = try Catalog.bundled()
        let counts = Dictionary(grouping: c.types, by: \.tier).mapValues(\.count)
        XCTAssertEqual(counts[.legendary], 1)
        XCTAssertGreaterThan(counts[.common]!, counts[.uncommon]!)
        XCTAssertGreaterThan(counts[.uncommon]!, counts[.rare]!)
        XCTAssertNil(c.info(.common).glow, "commons don't glow")
        for t in [Tier.uncommon, .rare, .epic, .legendary] { XCTAssertNotNil(c.info(t).glow) }
    }

    func testValidationCatchesProblems() throws {
        let c = try Catalog.bundled()
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        var types = json["types"] as! [[String: Any]]
        types[1]["id"] = types[0]["id"]
        types[2]["abilities"] = ["heal"]
        types[3]["set"] = "moon"
        json["types"] = types
        let broken = try JSONDecoder().decode(Catalog.self, from: JSONSerialization.data(withJSONObject: json))
        let problems = broken.validate()
        XCTAssertTrue(problems.contains { $0.contains("duplicate id") })
        XCTAssertTrue(problems.contains { $0.contains("needs exactly 2 abilities") })
        XCTAssertTrue(problems.contains { $0.contains("unknown set moon") })
    }
}
