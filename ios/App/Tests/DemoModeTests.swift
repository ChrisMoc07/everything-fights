import XCTest
import UIKit
import Metal
import SwiftUI
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class DemoModeTests: XCTestCase {
    func testDemoModeIsFullAndOffline() async {
        let model = AppModel(directory: tempDir(), demo: true)
        XCTAssertTrue(model.isDemo)
        XCTAssertTrue(model.isSignedIn)
        XCTAssertGreaterThan(model.state.cards.count, 15)
        XCTAssertEqual(model.marketList.count, model.catalog.types.count)
        XCTAssertNotNil(model.arena)
        XCTAssertFalse(model.arenaOpponents.isEmpty)
        let snap = await model.market("cactus_v1")
        XCTAssertNotNil(snap?.bestBid)
        let hist = await model.history("cactus_v1", bucket: 3600)
        XCTAssertEqual(hist?.candles.count, 48)
        await model.sync() // must not try the network
        XCTAssertEqual(model.lastSyncMessage, "Demo mode: nothing is sent anywhere.")
    }

    func testDemoNeverOverwritesTheRealSave() async {
        let dir = tempDir()
        let real = AppModel(directory: dir)
        _ = await real.scan(labels: [ClassifierLabel("cactus", 0.92)])
        _ = AppModel(directory: dir, demo: true)
        XCTAssertEqual(AppModel(directory: dir).state.cards.count, 1)
    }

    func testArenaFightInDemoPlaysAndRecords() async throws {
        let model = AppModel(directory: tempDir(), demo: true)
        let team = Array(model.ownedTypes.prefix(3))
        let opp = try XCTUnwrap(model.arenaOpponents.first)
        let before = try XCTUnwrap(model.arena)
        let fought = await model.arenaFight(opponent: opp, team: team)
        let match = try XCTUnwrap(fought)
        guard case let .arena(fight, verified) = match.kind else { return XCTFail("not an arena match") }
        XCTAssertTrue(verified, "the phone's replay matches")
        XCTAssertEqual(match.team.map(\.id), team.map(\.id))
        XCTAssertEqual(match.result.winner == .left, fight.won)
        let xp = model.recordArena(fight, team: match.team, result: match.result)
        XCTAssertGreaterThan(xp, 0)
        XCTAssertEqual(model.arena?.rating, fight.rating.after)
        XCTAssertEqual(model.arena?.recent.first?.battleId, fight.battleId)
        XCTAssertEqual((model.arena?.wins ?? 0) + (model.arena?.losses ?? 0), before.wins + before.losses + (fight.result == "draw" ? 0 : 1))
        // a defense in the history plays from the defender's side
        let defense = try XCTUnwrap(model.arena?.recent.first { $0.isDefense })
        let replay = try XCTUnwrap(model.arenaMatch(for: defense, replayOnly: true))
        XCTAssertEqual(replay.team.map(\.id), defense.defenderTeam)
    }
}
