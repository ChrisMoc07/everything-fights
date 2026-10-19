import Foundation
import XCTest
@testable import EverythingFightsKit

final class SoundTests: XCTestCase {
    let synth = SoundSynth()

    func testEveryEffectIsAValidWavFile() {
        for e in SoundEffect.allCases {
            let w = synth.wav(e)
            XCTAssertEqual(String(decoding: w[0..<4], as: UTF8.self), "RIFF", e.rawValue)
            XCTAssertEqual(String(decoding: w[8..<12], as: UTF8.self), "WAVE", e.rawValue)
            XCTAssertEqual(String(decoding: w[36..<40], as: UTF8.self), "data", e.rawValue)
            let n = synth.samples(e).count
            XCTAssertEqual(w.count, 44 + n * 2, e.rawValue)
            XCTAssertGreaterThan(n, 1000, e.rawValue)
        }
    }

    func testNothingClipsAndNothingClicks() {
        for e in SoundEffect.allCases {
            let s = synth.samples(e)
            let peak = s.map(abs).max() ?? 0
            XCTAssertLessThanOrEqual(peak, SoundSynth.peak + 1e-6, "\(e) clips")
            XCTAssertGreaterThan(peak, 0.2, "\(e) is too quiet")
            // envelopes start and end at silence, so no pops
            XCTAssertLessThan(abs(s.first!), 0.05, "\(e) starts with a click")
            XCTAssertLessThan(s.suffix(20).map(abs).max()!, 0.05, "\(e) ends with a click")
        }
    }

    func testFeedbackSoundsAreShortAndCelebrationsAreLonger() {
        XCTAssertLessThan(synth.duration(.tap), 0.1)
        XCTAssertLessThan(synth.duration(.hit), 0.2)
        XCTAssertGreaterThan(synth.duration(.victory), 0.8)
    }

    func testRarerRevealsSoundBigger() {
        let tiers = Tier.allCases
        let lengths = tiers.map { synth.duration(.reveal($0)) }
        XCTAssertEqual(lengths, lengths.sorted(), "rarer reveals last longer")
        let voices = tiers.map { synth.voices(.reveal($0)).count }
        XCTAssertEqual(voices, voices.sorted(), "rarer reveals have more voices")
        XCTAssertGreaterThan(voices.last!, voices.first! * 4)
    }

    func testDeterministic() {
        XCTAssertEqual(synth.wav(.revealLegendary), synth.wav(.revealLegendary))
    }

    func testBattleEventsMapToSounds() {
        func ev(_ k: BattleEngine.Event.Kind, crit: Bool = false) -> BattleEngine.Event {
            .init(round: 1, side: .left, fighter: "mug", kind: k, ability: .strike, amount: 5, crit: crit, targetHP: 10)
        }
        XCTAssertEqual(SoundEffect.forBattle(ev(.damage)), .hit)
        XCTAssertEqual(SoundEffect.forBattle(ev(.damage, crit: true)), .crit)
        XCTAssertEqual(SoundEffect.forBattle(ev(.faint)), .faint)
        XCTAssertNil(SoundEffect.forBattle(ev(.move)))
    }
}
