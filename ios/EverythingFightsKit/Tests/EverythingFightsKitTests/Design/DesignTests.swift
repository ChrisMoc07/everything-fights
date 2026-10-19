import XCTest
@testable import EverythingFightsKit

/// Holds the design system to the rules in docs/design.md.
final class DesignTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }

    func testHexRoundTripAndContrastMath() {
        XCTAssertEqual(RGB(hex: "#FF5A36")?.hex, "#FF5A36")
        XCTAssertNil(RGB(hex: "FF5A36"))
        XCTAssertNil(RGB(hex: "#GGGGGG"))
        XCTAssertEqual(RGB(1, 1, 1).contrast(with: RGB(0, 0, 0)), 21, accuracy: 0.01)
        XCTAssertEqual(RGB(0.5, 0.5, 0.5).contrast(with: RGB(0.5, 0.5, 0.5)), 1, accuracy: 1e-9)
    }

    func testTextIsReadableOnEveryBackground() {
        for bg in Style.backgrounds {
            XCTAssertGreaterThanOrEqual(Style.textPrimary.contrast(with: bg), 7, "primary text on \(bg.hex)")
            XCTAssertGreaterThanOrEqual(Style.textSecondary.contrast(with: bg), 4.5, "secondary text on \(bg.hex)")
        }
    }

    func testRarityColorsAreDistinctAndVisibleOnDark() {
        let colors = Tier.allCases.map { Style.color($0, catalog: catalog) }
        for i in colors.indices {
            XCTAssertGreaterThanOrEqual(colors[i].contrast(with: Style.ink), 3, "\(Tier.allCases[i]) glow must read on near-black")
            for j in colors.indices where j > i {
                XCTAssertGreaterThan(colors[i].distance(to: colors[j]), 60, "\(Tier.allCases[i]) vs \(Tier.allCases[j]) look too alike")
            }
        }
        XCTAssertEqual(Style.color(.legendary, catalog: catalog).hex, catalog.info(.legendary).glow, "glow comes from the shared catalog")
    }

    func testCeremonyScalesWithRarity() {
        let styles = Tier.allCases.map { Style.tier($0, catalog: catalog) }
        for (a, b) in zip(styles, styles.dropFirst()) {
            XCTAssertLessThan(a.foil, b.foil)
            XCTAssertLessThan(a.particles, b.particles)
            XCTAssertLessThan(a.charge, b.charge)
            XCTAssertLessThanOrEqual(a.ceremony, b.ceremony)
            XCTAssertGreaterThan(a.breathPeriod, b.breathPeriod, "rarer breathes faster")
            XCTAssertLessThanOrEqual(a.glowRadius, b.glowRadius)
        }
        XCTAssertEqual(styles[0].glowRadius, 0, "commons don't glow, so glow means something")
        XCTAssertEqual(styles[0].ceremony, .quick)
        XCTAssertEqual(styles[4].ceremony, .full)
        XCTAssertEqual(styles[4].foil, 1)
    }

    func testRevealHapticsBuildUpThenHitOnTheFlip() {
        for tier in Tier.allCases {
            let s = Style.tier(tier, catalog: catalog)
            let times = s.haptic.map(\.time)
            XCTAssertEqual(times, times.sorted(), "beats in order")
            XCTAssertTrue(s.haptic.allSatisfy { (0...1).contains($0.intensity) && (0...1).contains($0.sharpness) })
            let hit = s.haptic.first { abs($0.time - s.charge) < 1e-9 }
            XCTAssertNotNil(hit, "a beat lands exactly when the card flips")
            let before = s.haptic.filter { $0.time < s.charge }.map(\.intensity)
            XCTAssertEqual(before, before.sorted(), "the heartbeat rises")
            XCTAssertGreaterThanOrEqual(hit!.intensity, before.max() ?? 0)
        }
        let common = Style.tier(.common, catalog: catalog).haptic.first { $0.time == Style.tier(.common, catalog: catalog).charge }!
        let legendary = Style.tier(.legendary, catalog: catalog).haptic.first { $0.time == Style.tier(.legendary, catalog: catalog).charge }!
        XCTAssertGreaterThan(legendary.intensity, common.intensity)
    }

    func testElementGradientsAreDistinct() {
        let lights = Element.allCases.map { ElementStyle.gradient($0).0 }
        for i in lights.indices { for j in lights.indices where j > i { XCTAssertGreaterThan(lights[i].distance(to: lights[j]), 60) } }
        for e in Element.allCases {
            let (light, deep) = ElementStyle.gradient(e)
            XCTAssertGreaterThan(light.luminance, deep.luminance, "\(e): light end is lighter")
        }
    }

    func testCardFramesUnlockInOrder() {
        let levels = CardFrame.allCases.map(\.unlockLevel)
        XCTAssertEqual(levels, levels.sorted())
        XCTAssertEqual(CardFrame.classic.unlockLevel, 1)
        XCTAssertTrue(CardFrame.allCases.allSatisfy { $0.colors.count >= 2 })
    }
}

final class JuiceTests: XCTestCase {
    var catalog: Catalog!
    override func setUpWithError() throws { catalog = try Catalog.bundled() }
    func f(_ id: String) -> FighterTemplate { FighterTemplate(type: catalog.type(id)!, catalog: catalog) }

    func battle(_ seed: UInt64 = 3) -> BattleEngine.Result {
        BattleEngine(catalog: catalog).fight(left: [f("mug"), f("cat"), f("guitar")], right: [f("pebble"), f("dog"), f("tortoise")], seed: seed)
    }

    func testOneBeatPerEventInTimeOrder() {
        let r = battle()
        let beats = Juice.beats(for: r, catalog: catalog)
        XCTAssertEqual(beats.map(\.event), r.events)
        XCTAssertEqual(beats.map(\.at), beats.map(\.at).sorted())
        XCTAssertGreaterThan(Juice.duration(beats), beats.last!.at)
    }

    func testHitsAreSizedToTheDamage() {
        for seed in 0..<20 as Range<UInt64> {
            for b in Juice.beats(for: battle(seed), catalog: catalog) where b.event.kind == .damage {
                XCTAssertGreaterThanOrEqual(b.shake, Juice.minShake)
                XCTAssertLessThanOrEqual(b.shake, Juice.maxShake)
                XCTAssertGreaterThanOrEqual(b.hitStop, 0.06)
                XCTAssertLessThanOrEqual(b.hitStop, 0.09 + 1e-9)
                if b.event.crit { XCTAssertTrue(b.flash, "crits always flash") }
                XCTAssertEqual(b.float, .damage(b.event.amount, crit: b.event.crit))
                XCTAssertNotEqual(b.floatSide, b.event.side, "damage numbers float over the target")
            }
        }
        // bigger hits shake harder
        let dmg = (0..<20 as Range<UInt64>).flatMap { Juice.beats(for: battle($0), catalog: catalog) }.filter { $0.event.kind == .damage && !$0.event.crit }
        let small = dmg.min { $0.event.amount < $1.event.amount }!, big = dmg.max { $0.event.amount < $1.event.amount }!
        XCTAssertGreaterThan(big.shake, small.shake)
    }

    func testHapticsAreRateLimitedAndFadeOnLongStreaks() {
        let beats = Juice.beats(for: battle(), catalog: catalog)
        let times = beats.filter { $0.haptic != nil }.map(\.at)
        for (a, b) in zip(times, times.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, Juice.minHapticGap - 1e-9) }
        // a long fight between two tanks has more than 10 hits in a row
        let long = BattleEngine(catalog: catalog).fight(left: [f("tortoise")], right: [f("pebble")], seed: 1)
        var streak = 0, longest = 0
        for b in Juice.beats(for: long, catalog: catalog) {
            if b.event.kind == .enter || b.event.kind == .faint { streak = 0 }
            if b.event.kind == .damage {
                streak += 1
                longest = max(longest, streak)
                if streak > Juice.fatigueAfter, let h = b.haptic { XCTAssertLessThanOrEqual(h.intensity, 0.35 + 1e-9, "fatigued") }
            }
        }
        XCTAssertGreaterThan(longest, Juice.fatigueAfter, "the test fight is long enough to check fatigue")
    }

    func testReduceMotionAndHapticsOff() {
        let beats = Juice.beats(for: battle(), catalog: catalog, settings: JuiceSettings(reduceMotion: true, haptics: false))
        XCTAssertTrue(beats.allSatisfy { $0.shake == 0 && $0.hitStop == 0 && !$0.flash && $0.haptic == nil })
        XCTAssertTrue(beats.contains { $0.float != nil }, "numbers still show")
    }

    func testDoubleSpeedHalvesTheShow() {
        let r = battle()
        let normal = Juice.duration(Juice.beats(for: r, catalog: catalog))
        let fast = JuiceSettings(speed: 2)
        let quick = Juice.duration(Juice.beats(for: r, catalog: catalog, settings: fast), settings: fast)
        XCTAssertEqual(quick, normal / 2, accuracy: 1e-6)
    }

    func testRecapAddsUp() {
        for seed in 0..<15 as Range<UInt64> {
            let r = battle(seed)
            let recap = BattleRecap(r)
            let left = r.events.filter { $0.kind == .damage && $0.side == .left }.reduce(0) { $0 + $1.amount }
            XCTAssertEqual(recap.damageDealt[.left], left)
            XCTAssertEqual(recap.biggestHit?.amount, r.events.filter { $0.kind == .damage }.map(\.amount).max())
            if let w = r.winner, r.rounds < 60 {
                XCTAssertEqual(recap.knockouts[w], 3 - (w == .left ? r.rightRemaining : r.leftRemaining))
                XCTAssertNotNil(recap.mvp)
                let mvpSide = r.events.contains { $0.side == w && $0.fighter == recap.mvp! }
                XCTAssertTrue(mvpSide, "the MVP fought for the winners")
            }
        }
    }
}
