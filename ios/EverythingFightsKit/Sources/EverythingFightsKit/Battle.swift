import Foundation

/// A deterministic automatic battle between two teams (1 to 3 fighters each).
/// Same teams + same seed = same battle, on every device, so a battle can be replayed or shared.
public struct BattleEngine: Sendable {
    public let catalog: Catalog
    public var maxRounds = 60
    public var critChance = 0.08
    public var critMultiplier = 1.5

    public init(catalog: Catalog) { self.catalog = catalog }

    public enum Side: String, Codable, Sendable { case left, right }

    public struct Event: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable {
            case enter, move, damage, dodge, heal, shield, stunned, skipped, burnTick, faint, focus, weaken, missedStun
        }
        public let round: Int
        public let side: Side
        public let fighter: String   // type id of the actor (or the fighter affected, for ticks)
        public let kind: Kind
        public let ability: AbilityID?
        public let amount: Int
        public let crit: Bool
        public let targetHP: Int?    // hp of the affected fighter afterwards
    }

    public struct Result: Sendable, Equatable {
        public let winner: Side?     // nil = draw
        public let rounds: Int
        public let events: [Event]
        public let leftRemaining: Int
        public let rightRemaining: Int
    }

    final class Combatant {
        let template: FighterTemplate
        let side: Side
        var hp: Int
        var cooldowns: [AbilityID: Int] = [:]
        var shieldTurns = 0
        var shieldFraction = 0.0
        var stunned = false
        var burnTurns = 0
        var burnTick = 0
        var focus = 1.0
        var weakenTurns = 0
        var weakenCut = 0.0

        init(_ t: FighterTemplate, _ side: Side) {
            template = t
            self.side = side
            hp = t.stats.hp
        }

        var maxHP: Int { template.stats.hp }
        var alive: Bool { hp > 0 }
        var attack: Double { Double(template.stats.attack) * (weakenTurns > 0 ? 1 - weakenCut : 1) }
        func ready(_ a: AbilityID) -> Bool { (cooldowns[a] ?? 0) == 0 }
    }

    public func fight(left: [FighterTemplate], right: [FighterTemplate], seed: UInt64) -> Result {
        precondition(!left.isEmpty && !right.isEmpty && left.count <= 3 && right.count <= 3)
        var rng = SeededRandom(seed: seed)
        let L = left.map { Combatant($0, .left) }
        let R = right.map { Combatant($0, .right) }
        var li = 0, ri = 0
        var events: [Event] = []
        var round = 0

        func log(_ c: Combatant, _ kind: Event.Kind, _ ability: AbilityID? = nil, _ amount: Int = 0, crit: Bool = false, target: Combatant? = nil) {
            events.append(Event(round: round, side: c.side, fighter: c.template.id, kind: kind, ability: ability,
                                amount: amount, crit: crit, targetHP: (target ?? c).hp))
        }
        log(L[0], .enter)
        log(R[0], .enter)

        while li < L.count && ri < R.count && round < maxRounds {
            round += 1
            let a = L[li], b = R[ri]
            // faster acts first; ties broken by the seeded generator
            let order: [Combatant]
            if a.template.stats.speed != b.template.stats.speed {
                order = a.template.stats.speed > b.template.stats.speed ? [a, b] : [b, a]
            } else {
                order = rng.unit() < 0.5 ? [a, b] : [b, a]
            }
            for actor in order {
                let target = actor === a ? b : a
                guard actor.alive, target.alive else { continue }
                // burn ticks at the start of the burning fighter's turn
                if actor.burnTurns > 0 {
                    actor.hp = max(0, actor.hp - actor.burnTick)
                    actor.burnTurns -= 1
                    log(actor, .burnTick, nil, actor.burnTick)
                    if !actor.alive { log(actor, .faint); continue }
                }
                if actor.stunned {
                    actor.stunned = false
                    log(actor, .skipped)
                } else {
                    act(actor, target, &rng, log)
                }
                // end of the actor's turn: tick down its timers
                for (k, v) in actor.cooldowns where v > 0 { actor.cooldowns[k] = v - 1 }
                if actor.shieldTurns > 0 { actor.shieldTurns -= 1 }
                if actor.weakenTurns > 0 { actor.weakenTurns -= 1 }
                if !target.alive { log(target, .faint) }
            }
            if !L[li].alive { li += 1; if li < L.count { log(L[li], .enter) } }
            if !R[ri].alive { ri += 1; if ri < R.count { log(R[ri], .enter) } }
        }

        let leftAlive = L.filter(\.alive).count
        let rightAlive = R.filter(\.alive).count
        let winner: Side?
        if leftAlive > 0 && rightAlive == 0 { winner = .left }
        else if rightAlive > 0 && leftAlive == 0 { winner = .right }
        else {
            // out of rounds: compare remaining health share
            let lh = L.reduce(0.0) { $0 + Double($1.hp) / Double($1.maxHP) }
            let rh = R.reduce(0.0) { $0 + Double($1.hp) / Double($1.maxHP) }
            winner = abs(lh - rh) < 1e-9 ? nil : (lh > rh ? .left : .right)
        }
        return Result(winner: winner, rounds: round, events: events, leftRemaining: leftAlive, rightRemaining: rightAlive)
    }

    /// Simple, predictable policy so players can reason about their team.
    func choose(_ me: Combatant, _ foe: Combatant) -> AbilityID {
        let specials = me.template.type.abilities.filter { me.ready($0) }
        let hpShare = Double(me.hp) / Double(me.maxHP)
        if me.focus > 1.0 {
            // spend a focus on the biggest hit available
            for preferred in [AbilityID.heavyHit, .drain, .doubleTap] where specials.contains(preferred) { return preferred }
            return .strike
        }
        if hpShare < 0.45, specials.contains(.heal) { return .heal }
        if hpShare < 0.75, me.shieldTurns == 0, specials.contains(.shield) { return .shield }
        if me.focus == 1.0, specials.contains(.focus) { return .focus }
        if foe.burnTurns == 0, specials.contains(.burn) { return .burn }
        if foe.weakenTurns == 0, specials.contains(.weaken) { return .weaken }
        if !foe.stunned, specials.contains(.stun) { return .stun }
        for preferred in [AbilityID.heavyHit, .doubleTap, .drain] where specials.contains(preferred) { return preferred }
        return .strike
    }

    private func damage(_ me: Combatant, _ foe: Combatant, power: Double, _ rng: inout SeededRandom) -> (Int, Bool) {
        let def = Double(foe.template.stats.defense)
        let mitigation = 1.0 - def / (def + 60.0)
        let element = catalog.elements.multiplier(attacker: me.template.type.element, defender: foe.template.type.element)
        let crit = rng.unit() < critChance
        let variance = 0.9 + 0.2 * rng.unit()
        var raw = me.attack * power * 4.0 * mitigation * element * variance * me.focus
        if crit { raw *= critMultiplier }
        if foe.shieldTurns > 0 { raw *= (1 - foe.shieldFraction) }
        return (max(1, Int(raw.rounded())), crit)
    }

    /// Faster fighters sometimes slip a hit: 1% per point of speed advantage, up to 20%.
    func dodgeChance(attacker: Combatant, defender: Combatant) -> Double {
        min(0.20, max(0, Double(defender.template.stats.speed - attacker.template.stats.speed) * 0.01))
    }

    private func hit(_ me: Combatant, _ foe: Combatant, _ ability: AbilityID, power: Double, _ rng: inout SeededRandom,
                     _ log: (Combatant, Event.Kind, AbilityID?, Int, Bool, Combatant?) -> Void) -> Int {
        if rng.unit() < dodgeChance(attacker: me, defender: foe) {
            log(foe, .dodge, ability, 0, false, nil)
            return 0
        }
        let (d, crit) = damage(me, foe, power: power, &rng)
        foe.hp = max(0, foe.hp - d)
        log(me, .damage, ability, d, crit, foe)
        return d
    }

    private func act(_ me: Combatant, _ foe: Combatant, _ rng: inout SeededRandom,
                     _ log: (Combatant, Event.Kind, AbilityID?, Int, Bool, Combatant?) -> Void) {
        let id = choose(me, foe)
        let spec = AbilitySpec.of(id)
        me.cooldowns[id] = spec.cooldown
        log(me, .move, id, 0, false, nil)
        var usedFocus = false
        switch spec.kind {
        case let .damage(power, hits):
            for _ in 0..<hits where foe.alive { _ = hit(me, foe, id, power: power, &rng, log) }
            usedFocus = true
        case let .shield(fraction, turns):
            me.shieldFraction = fraction
            me.shieldTurns = turns + 1 // survives the end of this turn's tick-down
            log(me, .shield, id, Int(fraction * 100), false, nil)
        case let .heal(fraction):
            let amount = min(me.maxHP - me.hp, Int((Double(me.maxHP) * fraction).rounded()))
            me.hp += amount
            log(me, .heal, id, amount, false, nil)
        case let .stun(power, chance):
            _ = hit(me, foe, id, power: power, &rng, log)
            usedFocus = true
            if foe.alive {
                if rng.unit() < chance { foe.stunned = true; log(foe, .stunned, id, 0, false, nil) }
                else { log(foe, .missedStun, id, 0, false, nil) }
            }
        case let .burn(power, tick, turns):
            _ = hit(me, foe, id, power: power, &rng, log)
            usedFocus = true
            foe.burnTurns = turns
            foe.burnTick = max(1, Int((Double(foe.maxHP) * tick).rounded()))
        case let .drain(power, lifesteal):
            let d = hit(me, foe, id, power: power, &rng, log)
            usedFocus = true
            let healed = min(me.maxHP - me.hp, Int((Double(d) * lifesteal).rounded()))
            if healed > 0 { me.hp += healed; log(me, .heal, id, healed, false, nil) }
        case let .focus(power, multiplier):
            _ = hit(me, foe, id, power: power, &rng, log)
            me.focus = multiplier
            log(me, .focus, id, Int((multiplier - 1) * 100), false, nil)
        case let .weaken(power, cut, turns):
            _ = hit(me, foe, id, power: power, &rng, log)
            usedFocus = true
            foe.weakenCut = cut
            foe.weakenTurns = turns + 1
            log(foe, .weaken, id, Int(cut * 100), false, nil)
        }
        if usedFocus { me.focus = 1.0 }
    }
}
