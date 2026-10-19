import XCTest
import UIKit
import Metal
import SwiftUI
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class LookAndFeelTests: XCTestCase {
    func testShareImageRenders() async throws {
        let model = AppModel(directory: tempDir())
        guard case let .card(card, _) = await model.scan(labels: [ClassifierLabel("guitar", 0.9)]) else { return XCTFail() }
        XCTAssertNotNil(ShareCardRenderer.render(card: card, catalog: model.catalog, photo: nil))
    }

    func testShadersAreCompiledIntoTheApp() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        let library = try device.makeDefaultLibrary(bundle: .main)
        for name in ["holoFoil", "shockwave", "heatHaze"] {
            XCTAssertTrue(library.functionNames.contains(name), "\(name) missing from the app's Metal library")
        }
    }

    func testSoundsRenderAndPlayWithoutCrashing() async throws {
        SoundPlayer.shared.prepare()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        for e in SoundEffect.allCases { SoundPlayer.shared.play(e, volume: 0) }
    }

    func testEffectsAndCardBackRender() throws {
        let catalog = try Catalog.bundled()
        let type = try XCTUnwrap(catalog.type("parrot"))
        let card = PersonalCard(typeID: type.id, flavor: TemplateFlavorGenerator().make(for: type, seed: "t"), photoFilename: nil)
        let back = ImageRenderer(content: CardBackView(type: type, card: card, catalog: catalog, frame: .prism).frame(width: 360))
        XCTAssertNotNil(back.uiImage)
        for shape in BattleFX.Shape.allCases {
            let fx = BattleFX(shape: shape, color: Style.accent, count: 8, duration: 0.5, anchor: .actor)
            let r = ImageRenderer(content: BattleFXView(fx: fx, seed: shape.rawValue).frame(width: 160, height: 160))
            XCTAssertNotNil(r.uiImage, shape.rawValue)
        }
    }
}
