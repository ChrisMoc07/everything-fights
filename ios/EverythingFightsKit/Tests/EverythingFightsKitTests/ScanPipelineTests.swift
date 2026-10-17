import XCTest
@testable import EverythingFightsKit

final class ScanPipelineTests: XCTestCase {
    var pipeline: ScanPipeline!
    override func setUpWithError() throws {
        let c = try Catalog.bundled()
        pipeline = ScanPipeline(catalog: c, flavor: ResilientFlavorSource(primary: nil))
    }

    func testAMatchedScanBecomesACardAndAQueuedClaim() async {
        let (r, s) = await pipeline.process(labels: [ClassifierLabel("cactus", 0.9)], containsPeopleOrText: false,
                                            photoFilename: "p1.jpg", state: GameState())
        guard case let .card(card, isNew) = r else { return XCTFail("\(r)") }
        XCTAssertTrue(isNew)
        XCTAssertEqual(card.typeID, "cactus")
        XCTAssertEqual(card.photoFilename, "p1.jpg")
        XCTAssertEqual(card.claim, .pending)
        XCTAssertEqual(s.queued.count, 1)
        XCTAssertEqual(s.allowance.used, 1)

        let (r2, _) = await pipeline.process(labels: [ClassifierLabel("cactus", 0.9)], containsPeopleOrText: false,
                                             photoFilename: nil, state: s)
        guard case let .card(_, isNew2) = r2 else { return XCTFail() }
        XCTAssertFalse(isNew2, "second cactus is a duplicate")
    }

    func testFailedScansDontUseTheAllowance() async {
        let (r, s) = await pipeline.process(labels: [ClassifierLabel("refrigerator", 0.9)], containsPeopleOrText: false,
                                            photoFilename: nil, state: GameState())
        XCTAssertEqual(r, .unknown(topLabels: ["refrigerator"]))
        XCTAssertEqual(s.allowance.used, 0)
        let (r2, s2) = await pipeline.process(labels: [ClassifierLabel("mug", 0.9)], containsPeopleOrText: true,
                                              photoFilename: nil, state: GameState())
        guard case .refused = r2 else { return XCTFail() }
        XCTAssertTrue(s2.cards.isEmpty)
    }

    func testDailyScanLimit() async {
        var s = GameState()
        s.allowance = ScanAllowance(perDay: 1)
        (_, s) = await pipeline.process(labels: [ClassifierLabel("mug", 0.9)], containsPeopleOrText: false, photoFilename: nil, state: s)
        let (r, s2) = await pipeline.process(labels: [ClassifierLabel("dog", 0.9)], containsPeopleOrText: false, photoFilename: nil, state: s)
        XCTAssertEqual(r, .outOfScans)
        XCTAssertEqual(s2.cards.count, 1)
    }

    func testOpponentsAreDeterministicAndDistinct() throws {
        let c = try Catalog.bundled()
        let a = Opponents.team(seed: "x", size: 3, catalog: c)
        XCTAssertEqual(a.map(\.id), Opponents.team(seed: "x", size: 3, catalog: c).map(\.id))
        XCTAssertEqual(Set(a.map(\.id)).count, 3)
    }
}
