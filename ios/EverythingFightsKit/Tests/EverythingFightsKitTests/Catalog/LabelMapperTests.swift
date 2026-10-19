import XCTest
@testable import EverythingFightsKit

final class LabelMapperTests: XCTestCase {
    var mapper: LabelMapper!
    override func setUpWithError() throws { mapper = LabelMapper(catalog: try Catalog.bundled()) }

    func typeID(_ o: ScanOutcome) -> String? {
        if case let .matched(t, _, _) = o { return t.id }
        return nil
    }

    func testExactLabel() {
        XCTAssertEqual(typeID(mapper.map([ClassifierLabel("cactus", 0.9)])), "cactus")
        XCTAssertEqual(typeID(mapper.map([ClassifierLabel("Coffee Mug", 0.7)])), "mug")
    }

    func testMoreSpecificLabelContainingASynonym() {
        XCTAssertEqual(typeID(mapper.map([ClassifierLabel("electric_guitar", 0.8)])), "guitar")
        XCTAssertEqual(typeID(mapper.map([ClassifierLabel("acoustic guitar", 0.8)])), "guitar")
    }

    func testBelowThresholdIsUnknown() {
        guard case let .unknown(top) = mapper.map([ClassifierLabel("cactus", 0.1), ClassifierLabel("sky", 0.05)]) else {
            return XCTFail("expected unknown")
        }
        XCTAssertEqual(top, ["cactus", "sky"])
    }

    func testUnsupportedObjectsAreUnknown() {
        guard case .unknown = mapper.map([ClassifierLabel("refrigerator", 0.95)]) else { return XCTFail() }
        guard case .unknown = mapper.map([]) else { return XCTFail() }
    }

    func testPeopleAndDocumentsAreRefused() {
        guard case .refused = mapper.map([ClassifierLabel("person", 0.8), ClassifierLabel("mug", 0.6)]) else { return XCTFail() }
        guard case .refused = mapper.map([ClassifierLabel("document", 0.5)]) else { return XCTFail() }
        // a faint person label doesn't block an obvious object
        XCTAssertEqual(typeID(mapper.map([ClassifierLabel("mug", 0.9), ClassifierLabel("person", 0.2)])), "mug")
    }

    func testPicksTheBestScoringType() {
        let o = mapper.map([ClassifierLabel("bird", 0.6), ClassifierLabel("parrot", 0.55)])
        XCTAssertEqual(typeID(o), "pigeon", "bird (0.6 x 1.0) beats parrot (0.55 x 1.0)")
        let o2 = mapper.map([ClassifierLabel("bird", 0.4), ClassifierLabel("macaw", 0.7)])
        XCTAssertEqual(typeID(o2), "parrot")
    }

    func testNormalize() {
        XCTAssertEqual(LabelMapper.normalize("  Fire-Hydrant!! "), "fire_hydrant")
        XCTAssertEqual(LabelMapper.normalize("Traffic  Cone"), "traffic_cone")
    }

    func testEveryCatalogTypeIsReachableFromItsOwnLabels() throws {
        let c = try Catalog.bundled()
        for t in c.types {
            // its first label alone must map to it
            XCTAssertEqual(typeID(mapper.map([ClassifierLabel(t.visionLabels[0], 0.9)])), t.id, t.id)
        }
    }
}
