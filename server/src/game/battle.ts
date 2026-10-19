import type { Catalog, CatalogType } from "../catalog.js";
import { fnv1a, SeededRandom } from "./rng.js";

// Line-for-line port of the app's battle engine (EverythingFightsKit/Battle/BattleEngine.swift).
// Same teams + same seed = same fight here and on every phone. Both test suites replay
// catalog/battle-golden.json, so the two versions can't drift apart.

export type AbilityId =
  | "strike" | "heavy_hit" | "double_tap" | "shield" | "heal" | "stun" | "burn" | "drain" | "focus" | "weaken";

type AbilityKind =
  | { k: "damage"; power: number; hits: number }
  | { k: "shield"; fraction: number; turns: number }
  | { k: "heal"; fraction: number }
  | { k: "stun"; power: number; chance: number }
  | { k: "burn"; power: number; tick: number; turns: number }
  | { k: "drain"; power: number; lifesteal: number }
  | { k: "focus"; power: number; multiplier: number }
  | { k: "weaken"; power: number; cut: number; turns: number };

export const ABILITIES: Record<AbilityId, { kind: AbilityKind; cooldown: number }> = {
  strike: { kind: { k: "damage", power: 1.0, hits: 1 }, cooldown: 0 },
  heavy_hit: { kind: { k: "damage", power: 1.5, hits: 1 }, cooldown: 2 },
  double_tap: { kind: { k: "damage", power: 0.7, hits: 2 }, cooldown: 2 },
  shield: { kind: { k: "shield", fraction: 0.6, turns: 3 }, cooldown: 4 },
  heal: { kind: { k: "heal", fraction: 0.28 }, cooldown: 3 },
  stun: { kind: { k: "stun", power: 0.9, chance: 0.55 }, cooldown: 3 },
  burn: { kind: { k: "burn", power: 0.6, tick: 0.07, turns: 3 }, cooldown: 3 },
  drain: { kind: { k: "drain", power: 1.1, lifesteal: 0.5 }, cooldown: 2 },
  focus: { kind: { k: "focus", power: 0.6, multiplier: 1.8 }, cooldown: 3 },
  weaken: { kind: { k: "weaken", power: 0.7, cut: 0.3, turns: 2 }, cooldown: 3 },
};

export type Side = "left" | "right";
export type EventKind =
  | "enter" | "move" | "damage" | "dodge" | "heal" | "shield" | "stunned" | "skipped"
  | "burnTick" | "faint" | "focus" | "weaken" | "missedStun";

export interface BattleEvent {
  round: number;
  side: Side;
  fighter: string;
  kind: EventKind;
  ability: AbilityId | null;
  amount: number;
  crit: boolean;
  targetHP: number;
}

export interface BattleResult {
  winner: Side | null;
  rounds: number;
  events: BattleEvent[];
  leftRemaining: number;
  rightRemaining: number;
}

interface Stats {
  hp: number;
  attack: number;
  defense: number;
  speed: number;
}

export interface BattleCatalog extends Catalog {
  archetypes: Record<string, Stats>;
  elements: { beats: Record<string, string>; advantage: number };
}

class Combatant {
  hp: number;
  cooldowns = new Map<AbilityId, number>();
  shieldTurns = 0;
  shieldFraction = 0;
  stunned = false;
  burnTurns = 0;
  burnTick = 0;
  focus = 1.0;
  weakenTurns = 0;
  weakenCut = 0;

  constructor(
    readonly type: CatalogType,
    readonly stats: Stats,
    readonly side: Side,
  ) {
    this.hp = stats.hp;
  }

  get maxHP() {
    return this.stats.hp;
  }
  get alive() {
    return this.hp > 0;
  }
  get attack() {
    return this.stats.attack * (this.weakenTurns > 0 ? 1 - this.weakenCut : 1);
  }
  ready(a: AbilityId) {
    return (this.cooldowns.get(a) ?? 0) === 0;
  }
}

export class BattleEngine {
  maxRounds = 60;
  critChance = 0.08;
  critMultiplier = 1.5;
  private readonly byId: Map<string, CatalogType>;

  constructor(private readonly catalog: BattleCatalog) {
    this.byId = new Map(catalog.types.map((t) => [t.id, t]));
  }

  type(id: string): CatalogType | undefined {
    return this.byId.get(id);
  }

  private multiplier(attacker: string, defender: string): number {
    const { beats, advantage } = this.catalog.elements;
    if (beats[attacker] === defender) return advantage;
    if (beats[defender] === attacker) return 1.0 / advantage;
    return 1.0;
  }

  fight(left: string[], right: string[], seed: bigint): BattleResult {
    if (left.length < 1 || left.length > 3 || right.length < 1 || right.length > 3) throw new Error("teams must have 1 to 3 fighters");
    const make = (id: string, side: Side) => {
      const t = this.byId.get(id);
      if (!t) throw new Error(`unknown fighter ${id}`);
      return new Combatant(t, this.catalog.archetypes[t.archetype]!, side);
    };
    const rng = new SeededRandom(seed);
    const L = left.map((id) => make(id, "left"));
    const R = right.map((id) => make(id, "right"));
    let li = 0;
    let ri = 0;
    const events: BattleEvent[] = [];
    let round = 0;

    const log = (c: Combatant, kind: EventKind, ability: AbilityId | null = null, amount = 0, crit = false, target?: Combatant) => {
      events.push({ round, side: c.side, fighter: c.type.id, kind, ability, amount, crit, targetHP: (target ?? c).hp });
    };
    log(L[0]!, "enter");
    log(R[0]!, "enter");

    while (li < L.length && ri < R.length && round < this.maxRounds) {
      round += 1;
      const a = L[li]!;
      const b = R[ri]!;
      let order: Combatant[];
      if (a.stats.speed !== b.stats.speed) order = a.stats.speed > b.stats.speed ? [a, b] : [b, a];
      else order = rng.unit() < 0.5 ? [a, b] : [b, a];
      for (const actor of order) {
        const target = actor === a ? b : a;
        if (!actor.alive || !target.alive) continue;
        if (actor.burnTurns > 0) {
          actor.hp = Math.max(0, actor.hp - actor.burnTick);
          actor.burnTurns -= 1;
          log(actor, "burnTick", null, actor.burnTick);
          if (!actor.alive) {
            log(actor, "faint");
            continue;
          }
        }
        if (actor.stunned) {
          actor.stunned = false;
          log(actor, "skipped");
        } else {
          this.act(actor, target, rng, log);
        }
        for (const [k, v] of actor.cooldowns) if (v > 0) actor.cooldowns.set(k, v - 1);
        if (actor.shieldTurns > 0) actor.shieldTurns -= 1;
        if (actor.weakenTurns > 0) actor.weakenTurns -= 1;
        if (!target.alive) log(target, "faint");
      }
      if (!L[li]!.alive) {
        li += 1;
        if (li < L.length) log(L[li]!, "enter");
      }
      if (!R[ri]!.alive) {
        ri += 1;
        if (ri < R.length) log(R[ri]!, "enter");
      }
    }

    const leftAlive = L.filter((c) => c.alive).length;
    const rightAlive = R.filter((c) => c.alive).length;
    let winner: Side | null;
    if (leftAlive > 0 && rightAlive === 0) winner = "left";
    else if (rightAlive > 0 && leftAlive === 0) winner = "right";
    else {
      const lh = L.reduce((s, c) => s + c.hp / c.maxHP, 0.0);
      const rh = R.reduce((s, c) => s + c.hp / c.maxHP, 0.0);
      winner = Math.abs(lh - rh) < 1e-9 ? null : lh > rh ? "left" : "right";
    }
    return { winner, rounds: round, events, leftRemaining: leftAlive, rightRemaining: rightAlive };
  }

  private choose(me: Combatant, foe: Combatant): AbilityId {
    const specials = (me.type.abilities as AbilityId[]).filter((x) => me.ready(x));
    const has = (x: AbilityId) => specials.includes(x);
    const hpShare = me.hp / me.maxHP;
    if (me.focus > 1.0) {
      for (const p of ["heavy_hit", "drain", "double_tap"] as const) if (has(p)) return p;
      return "strike";
    }
    if (hpShare < 0.45 && has("heal")) return "heal";
    if (hpShare < 0.75 && me.shieldTurns === 0 && has("shield")) return "shield";
    if (me.focus === 1.0 && has("focus")) return "focus";
    if (foe.burnTurns === 0 && has("burn")) return "burn";
    if (foe.weakenTurns === 0 && has("weaken")) return "weaken";
    if (!foe.stunned && has("stun")) return "stun";
    for (const p of ["heavy_hit", "double_tap", "drain"] as const) if (has(p)) return p;
    return "strike";
  }

  private damage(me: Combatant, foe: Combatant, power: number, rng: SeededRandom): [number, boolean] {
    const def = foe.stats.defense;
    const mitigation = 1.0 - def / (def + 60.0);
    const element = this.multiplier(me.type.element, foe.type.element);
    const crit = rng.unit() < this.critChance;
    const variance = 0.9 + 0.2 * rng.unit();
    let raw = me.attack * power * 4.0 * mitigation * element * variance * me.focus;
    if (crit) raw *= this.critMultiplier;
    if (foe.shieldTurns > 0) raw *= 1 - foe.shieldFraction;
    return [Math.max(1, swiftRound(raw)), crit];
  }

  private dodgeChance(attacker: Combatant, defender: Combatant): number {
    return Math.min(0.2, Math.max(0, (defender.stats.speed - attacker.stats.speed) * 0.01));
  }

  private hit(me: Combatant, foe: Combatant, ability: AbilityId, power: number, rng: SeededRandom, log: Logger): number {
    if (rng.unit() < this.dodgeChance(me, foe)) {
      log(foe, "dodge", ability, 0, false);
      return 0;
    }
    const [d, crit] = this.damage(me, foe, power, rng);
    foe.hp = Math.max(0, foe.hp - d);
    log(me, "damage", ability, d, crit, foe);
    return d;
  }

  private act(me: Combatant, foe: Combatant, rng: SeededRandom, log: Logger) {
    const id = this.choose(me, foe);
    const spec = ABILITIES[id];
    me.cooldowns.set(id, spec.cooldown);
    log(me, "move", id);
    let usedFocus = false;
    const k = spec.kind;
    switch (k.k) {
      case "damage":
        for (let i = 0; i < k.hits; i++) if (foe.alive) this.hit(me, foe, id, k.power, rng, log);
        usedFocus = true;
        break;
      case "shield":
        me.shieldFraction = k.fraction;
        me.shieldTurns = k.turns + 1;
        log(me, "shield", id, Math.trunc(k.fraction * 100));
        break;
      case "heal": {
        const amount = Math.min(me.maxHP - me.hp, swiftRound(me.maxHP * k.fraction));
        me.hp += amount;
        log(me, "heal", id, amount);
        break;
      }
      case "stun":
        this.hit(me, foe, id, k.power, rng, log);
        usedFocus = true;
        if (foe.alive) {
          if (rng.unit() < k.chance) {
            foe.stunned = true;
            log(foe, "stunned", id);
          } else log(foe, "missedStun", id);
        }
        break;
      case "burn":
        this.hit(me, foe, id, k.power, rng, log);
        usedFocus = true;
        foe.burnTurns = k.turns;
        foe.burnTick = Math.max(1, swiftRound(foe.maxHP * k.tick));
        break;
      case "drain": {
        const d = this.hit(me, foe, id, k.power, rng, log);
        usedFocus = true;
        const healed = Math.min(me.maxHP - me.hp, swiftRound(d * k.lifesteal));
        if (healed > 0) {
          me.hp += healed;
          log(me, "heal", id, healed);
        }
        break;
      }
      case "focus":
        this.hit(me, foe, id, k.power, rng, log);
        me.focus = k.multiplier;
        log(me, "focus", id, Math.trunc((k.multiplier - 1) * 100));
        break;
      case "weaken":
        this.hit(me, foe, id, k.power, rng, log);
        usedFocus = true;
        foe.weakenCut = k.cut;
        foe.weakenTurns = k.turns + 1;
        log(foe, "weaken", id, Math.trunc(k.cut * 100));
        break;
    }
    if (usedFocus) me.focus = 1.0;
  }
}

type Logger = (c: Combatant, kind: EventKind, ability?: AbilityId | null, amount?: number, crit?: boolean, target?: Combatant) => void;

/** Rounds like Swift: halves go away from zero. (Math.round(-2.5) is -2, Swift says -3.) */
export function swiftRound(x: number): number {
  return x < 0 ? -Math.round(-x) : Math.round(x);
}

/** Fingerprint of a fight. The phone computes the same thing to check its replay. */
export function eventsHash(events: BattleEvent[]): string {
  const s = events
    .map((e) => `${e.round}|${e.side}|${e.fighter}|${e.kind}|${e.ability ?? ""}|${e.amount}|${e.crit ? 1 : 0}|${e.targetHP}`)
    .join("\n");
  return fnv1a(s).toString(16).padStart(16, "0");
}
