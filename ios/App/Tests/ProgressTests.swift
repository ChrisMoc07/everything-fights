import XCTest
import UIKit
import Metal
import SwiftUI
import EverythingFightsKit
@testable import EverythingFights

@MainActor
final class ProgressTests: XCTestCase {
    func testBattlesAreReplayable() async {
        let model = AppModel(directory: tempDir())
        _ = await model.scan(labels: [ClassifierLabel("dog", 0.9)])
        let team = model.ownedTypes
        XCTAssertEqual(team.map(\.id), ["dog"])
        let a = model.battle(team: team, opponentSeed: "seed-1")
        let b = model.battle(team: team, opponentSeed: "seed-1")
        XCTAssertEqual(a.result, b.result)
    }

    func testBattlesAndTheGauntletRecordProgress() async {
        let dir = tempDir()
        let model = AppModel(directory: dir)
        _ = await model.scan(labels: [ClassifierLabel("dog", 0.9)])
        let team = model.ownedTypes
        let quick = model.battle(team: team, opponentSeed: "s")
        XCTAssertGreaterThan(model.recordBattle(team: team, result: quick.result), 0)
        XCTAssertEqual(model.progress.stats.battlesPlayed, 1)

        XCTAssertNil(model.gauntletFight(team: team), "no run yet")
        model.startGauntlet()
        var floors = 0
        while let fight = model.gauntletFight(team: team), floors < 50 {
            _ = model.recordGauntlet(team: team, result: fight.result)
            floors += 1
        }
        XCTAssertTrue(model.gauntlet?.over ?? false, "a single dog loses eventually")
        XCTAssertEqual(model.progress.stats.gauntletBest, (model.gauntlet?.floor ?? 1) - 1)
        let reopened = AppModel(directory: dir)
        XCTAssertEqual(reopened.progress.stats.battlesPlayed, model.progress.stats.battlesPlayed, "progress is saved")
    }

    func testFreshInstallOnboardsAndResetDoesNot() {
        let model = AppModel(directory: tempDir())
        XCTAssertFalse(model.state.onboarded)
        model.finishOnboarding()
        XCTAssertTrue(model.state.onboarded)
        model.resetLocalData()
        XCTAssertTrue(model.state.onboarded, "erasing data doesn't replay the intro")
        XCTAssertEqual(model.quests.count, 3)
    }

    func testFramesNeedTheLevel() {
        let model = AppModel(directory: tempDir())
        model.selectFrame(.prism)
        XCTAssertEqual(model.progress.frame, .classic)
    }
}
