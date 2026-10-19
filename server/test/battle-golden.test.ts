import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { loadCatalog } from "../src/catalog.js";
import { ABILITIES, type BattleCatalog, BattleEngine, eventsHash, swiftRound } from "../src/game/battle.js";
import { fnv1a, SeededRandom } from "../src/game/rng.js";

interface GoldenBattle {
  left: string[];
  right: string[];
  seed: string;
  winner: "left" | "right" | null;
  rounds: number;
  leftRemaining: number;
  rightRemaining: number;
  eventCount: number;
  eventsHash: string;
  events?: Record<string, unknown>[];
}

const golden = JSON.parse(readFileSync(new URL("../../catalog/battle-golden.json", import.meta.url), "utf8")) as {
  engine: Record<string, number>;
  abilities: Record<string, Record<string, number | string>>;
  battles: GoldenBattle[];
};
const engine = new BattleEngine(loadCatalog() as BattleCatalog);

describe("TypeScript battle engine vs the iOS engine (golden file)", () => {
  it("uses the same engine constants", () => {
    expect(golden.engine).toEqual({ maxRounds: engine.maxRounds, critChance: engine.critChance, critMultiplier: engine.critMultiplier });
  });

  it("uses the same ability numbers", () => {
    for (const [id, g] of Object.entries(golden.abilities)) {
      const mine = ABILITIES[id as keyof typeof ABILITIES];
      expect(mine, id).toBeDefined();
      const { k, ...params } = mine.kind as Record<string, number | string>;
      expect({ kind: k, cooldown: mine.cooldown, ...params }, id).toEqual(g);
    }
    expect(Object.keys(ABILITIES).sort()).toEqual(Object.keys(golden.abilities).sort());
  });

  it(`replays all ${golden.battles.length} golden battles exactly`, () => {
    let full = 0;
    for (const [i, g] of golden.battles.entries()) {
      const r = engine.fight(g.left, g.right, BigInt(g.seed));
      if (g.events) {
        full++;
        expect(r.events, `battle ${i}`).toEqual(g.events.map((e) => ({ ability: null, ...e })));
      }
      expect(
        { winner: r.winner, rounds: r.rounds, l: r.leftRemaining, r: r.rightRemaining, n: r.events.length, h: eventsHash(r.events) },
        `battle ${i}`,
      ).toEqual({ winner: g.winner, rounds: g.rounds, l: g.leftRemaining, r: g.rightRemaining, n: g.eventCount, h: g.eventsHash });
    }
    expect(full).toBeGreaterThan(10);
  });
});

describe("SplitMix64 and FNV-1a", () => {
  it("wrap around 64 bits like Swift's &+ and &*", () => {
    const r = new SeededRandom(0xffffffffffffffffn);
    const a = r.next();
    expect(a).toBeLessThan(1n << 64n);
    expect(a).toBeGreaterThanOrEqual(0n);
    const u = new SeededRandom(42n).unit();
    expect(u).toBeGreaterThanOrEqual(0);
    expect(u).toBeLessThan(1);
  });

  it("hash known strings", () => {
    expect(fnv1a("")).toBe(0xcbf29ce484222325n);
    expect(fnv1a("a")).toBe(0xaf63dc4c8601ec8cn);
  });

  it("round halves away from zero like Swift", () => {
    expect(swiftRound(2.5)).toBe(3);
    expect(swiftRound(-2.5)).toBe(-3);
    expect(swiftRound(2.4999)).toBe(2);
  });
});
