import XCTest
@testable import EverythingFightsKit

final class CollectionTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }

    func card(_ type: String) -> PersonalCard {
        PersonalCard(typeID: type, flavor: TemplateFlavorGenerator().make(for: catalog.type(type)!, seed: type), photoFilename: nil)
    }

    func testMissingSlotsGlowByRarity() {
        let book = CollectionBook(catalog: catalog)
        XCTAssertEqual(book.state(of: catalog.type("mug")!), .missing(glow: nil, symbol: "circle"))
        XCTAssertEqual(book.state(of: catalog.type("venus_flytrap")!), .missing(glow: "#E8A400", symbol: "crown"))
    }

    func testDiscoveredAndOwnedAreSeparate() {
        var book = CollectionBook(catalog: catalog)
        var c = card("cactus")
        c.claim = .claimed
        book.add(c)
        XCTAssertEqual(book.state(of: catalog.type("cactus")!), .owned(cards: 1))
        // the player sold their cactus unit: the card stays in history, progress doesn't lie
        book.applyServerHoldings([:])
        XCTAssertEqual(book.state(of: catalog.type("cactus")!), .discoveredNotOwned(cards: 1))
        let outdoors = book.progress().first { $0.set.id == "outdoors" }!
        XCTAssertEqual(outdoors.discovered, 1)
        XCTAssertEqual(outdoors.owned, 0)
        // buying one back from the exchange counts as owned even without a card
        book.applyServerHoldings(["guitar_v1": 1, "cactus_v1": 2])
        XCTAssertEqual(book.state(of: catalog.type("guitar")!), .owned(cards: 0))
    }

    func testUnsyncedFindsStayOwnedUntilTheServerAnswers() {
        var book = CollectionBook(catalog: catalog)
        var c = card("dog")
        c.claim = .pending
        book.add(c)
        book.applyServerHoldings([:])
        XCTAssertEqual(book.state(of: catalog.type("dog")!), .owned(cards: 1))
    }

    func testSetProgressAndMostWanted() {
        var book = CollectionBook(catalog: catalog)
        for id in ["mug", "spoon", "kettle", "toaster", "frying_pan", "blender"] { var c = card(id); c.claim = .claimed; book.add(c) }
        XCTAssertTrue(book.progress().first { $0.set.id == "kitchen" }!.complete)
        XCTAssertEqual(book.mostWanted(limit: 1).first?.id, "venus_flytrap")
        XCTAssertEqual(book.discoveredCount, 6)
    }

    func testDailyThemeRotatesThroughEverySet() {
        var seen = Set<String>()
        let day: TimeInterval = 86_400
        for i in 0..<5 { seen.insert(DailyTheme.set(on: Date(timeIntervalSince1970: Double(i) * day + 3600), catalog: catalog).id) }
        XCTAssertEqual(seen.count, 5)
        let a = DailyTheme.set(on: Date(timeIntervalSince1970: 3600), catalog: catalog)
        let b = DailyTheme.set(on: Date(timeIntervalSince1970: 80_000), catalog: catalog)
        XCTAssertEqual(a, b, "same UTC day, same theme")
    }

    func testScanAllowanceResetsEachDay() {
        var a = ScanAllowance(perDay: 2)
        let d1 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(a.use(on: d1)); XCTAssertTrue(a.use(on: d1)); XCTAssertFalse(a.use(on: d1))
        XCTAssertEqual(a.remaining(on: d1), 0)
        let d2 = d1.addingTimeInterval(86_400)
        XCTAssertEqual(a.remaining(on: d2), 2)
        XCTAssertTrue(a.use(on: d2))
    }

    func testShareCardNeverIncludesPrivateDetails() {
        var c = card("guitar")
        c.city = "Champaign"
        let hidden = ShareCardContent(card: c, catalog: catalog, showCity: false)
        XCTAssertFalse(hidden.subtitle.contains("Champaign"))
        XCTAssertTrue(ShareCardContent(card: c, catalog: catalog, showCity: true).subtitle.contains("Champaign"))
        XCTAssertEqual(hidden.stats.map(\.value), [280, 22, 16, 34])
    }
}
