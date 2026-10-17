import XCTest
import UIKit
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class AppTests: XCTestCase {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ef-app-\(UUID().uuidString)")
    }

    /// Checks the catalog's vision labels against the labels Apple's classifier can actually
    /// produce on this OS. Prints any type that no real label reaches.
    func testCatalogLabelsExistInTheVisionTaxonomy() throws {
        let identifiers: [String]
        do { identifiers = try VisionScanner.supportedIdentifiers() } catch {
            throw XCTSkip("Vision classification isn't available here: \(error)")
        }
        let catalog = try Catalog.bundled()
        let mapper = LabelMapper(catalog: catalog)
        var reached = Set<String>()
        for id in identifiers {
            if case let .matched(t, _, _) = mapper.map([ClassifierLabel(id, 0.9)]) { reached.insert(t.id) }
        }
        let missing = catalog.types.map(\.id).filter { !reached.contains($0) }
        print("Vision taxonomy: \(identifiers.count) labels; catalog types reachable: \(reached.count)/\(catalog.types.count); missing: \(missing)")
        XCTAssertGreaterThanOrEqual(reached.count, 24, "too many catalog types can't be recognized: \(missing)")
    }

    func testScanningSavesACardThatSurvivesARestart() async throws {
        let dir = tempDir()
        let model = AppModel(directory: dir)
        let r = await model.scan(labels: [ClassifierLabel("cactus", 0.92)])
        guard case let .card(card, isNew) = r else { return XCTFail("\(r)") }
        XCTAssertTrue(isNew)
        XCTAssertEqual(model.book.state(of: model.catalog.type("cactus")!), .owned(cards: 1))
        let reopened = AppModel(directory: dir)
        XCTAssertEqual(reopened.state.cards.map(\.id), [card.id])
        XCTAssertEqual(reopened.state.queued.count, 1, "the claim waits to be sent")
    }

    func testRefusedAndUnknownScansKeepNothing() async {
        let model = AppModel(directory: tempDir())
        _ = await model.scan(labels: [ClassifierLabel("mug", 0.9)], peopleOrText: true)
        _ = await model.scan(labels: [ClassifierLabel("refrigerator", 0.9)])
        XCTAssertTrue(model.state.cards.isEmpty)
        XCTAssertEqual(model.scansLeftToday, 5)
    }

    func testShareImageRenders() async throws {
        let model = AppModel(directory: tempDir())
        guard case let .card(card, _) = await model.scan(labels: [ClassifierLabel("guitar", 0.9)]) else { return XCTFail() }
        XCTAssertNotNil(ShareCardRenderer.render(card: card, catalog: model.catalog, photo: nil))
    }

    func testBattlesAreReplayable() async {
        let model = AppModel(directory: tempDir())
        _ = await model.scan(labels: [ClassifierLabel("dog", 0.9)])
        let team = model.ownedTypes
        XCTAssertEqual(team.map(\.id), ["dog"])
        let a = model.battle(team: team, opponentSeed: "seed-1")
        let b = model.battle(team: team, opponentSeed: "seed-1")
        XCTAssertEqual(a.result, b.result)
    }

    func testPhotoStoreDownscalesAndDeletes() throws {
        let store = PhotoStore(directory: tempDir())
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000)).image { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        let name = try store.save(big)
        let loaded = try XCTUnwrap(store.load(name))
        XCTAssertLessThanOrEqual(max(loaded.size.width, loaded.size.height) * loaded.scale, 1024.5)
        store.delete(name)
        XCTAssertNil(store.load(name))
    }
}
