import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { type Catalog, loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { type BattleCatalog, BattleEngine, eventsHash } from "../src/game/battle.js";
import { buildApp } from "../src/http/app.js";
import { Arena, type ArenaConfig, eloDelta, leagueFor } from "../src/service/arena.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";

const base = loadCatalog() as Catalog & { arena: ArenaConfig };
let catalog = base;
let db: Db;
let app: FastifyInstance;
let clock: Date;
let seedCounter: bigint;
let exchange: Exchange;

async function start(arenaOverrides: Partial<ArenaConfig> = {}) {
  catalog = { ...base, arena: { ...base.arena, ...arenaOverrides } };
  exchange = await Exchange.open(db);
  const claims = new ClaimLedger(1000);
  await claims.load(db);
  const arena = new Arena(db, catalog, (p, m) => exchange.state.holding(p, m).owned, () => clock, () => (seedCounter += 7919n));
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, arena, now: () => clock });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  clock = new Date("2026-10-19T12:00:00Z");
  seedCounter = 1000n;
  await start();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

type Auth = Record<string, string>;
let claimN = 0;

async function player(id: string, fighters: string[]): Promise<Auth> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId: id } });
  const auth = { authorization: `Bearer ${r.json().token}` };
  for (const f of fighters) {
    const c = await app.inject({ method: "POST", url: "/v1/claims/scan", headers: auth, payload: { fighterType: f, claimId: `claim-${id}-${claimN++}` } });
    expect(c.statusCode).toBe(201);
  }
  return auth;
}

const defend = (auth: Auth, team: string[]) => app.inject({ method: "PUT", url: "/v1/arena/defense", headers: auth, payload: { team } });
const fight = (auth: Auth, opponent: string, team: string[], key: string) =>
  app.inject({ method: "POST", url: "/v1/arena/fights", headers: { ...auth, "idempotency-key": key }, payload: { opponent, team } });
const me = async (auth: Auth) => (await app.inject({ method: "GET", url: "/v1/arena/me", headers: auth })).json();

describe("Elo and leagues", () => {
  it("equal ratings move by half the K factor, and the favourite gains less", () => {
    expect(eloDelta(1000, 1000, 1, 32)).toBe(16);
    expect(eloDelta(1000, 1000, 0, 32)).toBe(-16);
    expect(eloDelta(1000, 1000, 0.5, 32)).toBe(0);
    expect(eloDelta(1400, 1000, 1, 32)).toBeLessThan(5);
    expect(eloDelta(1000, 1400, 1, 32)).toBeGreaterThan(27);
  });

  it("leagues come from the shared catalog", () => {
    const L = base.arena.leagues;
    expect(leagueFor(0, L).id).toBe("bronze");
    expect(leagueFor(1099, L).id).toBe("bronze");
    expect(leagueFor(1100, L).id).toBe("silver");
    expect(leagueFor(5000, L).id).toBe("champion");
    expect(L.map((l) => l.min)).toEqual([...L.map((l) => l.min)].sort((a, b) => a - b));
  });
});

describe("arena defense", () => {
  it("needs fighters you own", async () => {
    const a = await player("alice", ["mug", "cactus"]);
    expect((await defend(a, ["mug", "cactus"])).statusCode).toBe(200);
    expect((await defend(a, ["guitar"])).json()).toEqual({ error: "NOT_OWNED" });
    expect((await defend(a, ["mug", "mug"])).json()).toEqual({ error: "NOT_OWNED" }); // owns one mug
    expect((await defend(a, ["dragon"])).json()).toEqual({ error: "UNKNOWN_FIGHTER" });
    expect((await defend(a, [])).statusCode).toBe(400);
    expect((await defend(a, ["mug", "mug", "mug", "mug"])).statusCode).toBe(400);
    const p = await me(a);
    expect(p).toMatchObject({ rating: 1000, league: "bronze", defense: ["mug", "cactus"], defenseValid: true, fightsLeftToday: 20 });
  });
});

describe("arena fights", () => {
  it("the server runs the battle, the result replays exactly from the seed, and ratings are zero-sum", async () => {
    const a = await player("alice", ["mug", "cactus", "guitar"]);
    const b = await player("bobby", ["pebble", "stapler"]);
    await defend(b, ["pebble", "stapler"]);
    const r = await fight(a, "bobby", ["mug", "cactus", "guitar"], "fight-1");
    expect(r.statusCode).toBe(201);
    const o = r.json();
    expect(o.seed).toBe("8919");
    // replay with a fresh engine, the way a phone would
    const replay = new BattleEngine(catalog as unknown as BattleCatalog).fight(o.attackerTeam, o.defenderTeam, BigInt(o.seed));
    expect(eventsHash(replay.events)).toBe(o.eventsHash);
    expect(replay.rounds).toBe(o.rounds);
    expect(o.result).toBe(replay.winner === "left" ? "win" : replay.winner === "right" ? "loss" : "draw");
    expect(o.rating.after - o.rating.before).toBe(-(o.opponentRating.after - o.opponentRating.before));
    expect(Math.abs(o.rating.delta)).toBe(16);
    const pa = await me(a);
    const pb = await me(b);
    expect(pa.rating + pb.rating).toBe(2000);
    expect(pa.wins + pa.losses + pa.draws).toBe(1);
    expect(pa.recent[0]).toMatchObject({ role: "attack", opponent: "bobby", battleId: o.battleId });
    expect(pb.recent[0]).toMatchObject({ role: "defense", opponent: "alice", battleId: o.battleId });
    expect(pb.recent[0].result).not.toBe(o.result === "draw" ? "x" : o.result);
    // first fight also registered alice's team as her defense
    expect(pa.defense).toEqual(["mug", "cactus", "guitar"]);
  });

  it("a retried fight is a replay: same battle, no second rating change", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    await defend(b, ["pebble"]);
    const first = await fight(a, "bobby", ["mug"], "fight-1");
    const again = await fight(a, "bobby", ["mug"], "fight-1");
    expect(again.statusCode).toBe(201);
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(again.json().battleId).toBe(first.json().battleId);
    expect(again.json().seed).toBe(first.json().seed);
    expect((await me(a)).recent).toHaveLength(1);
    expect((await fight(a, "bobby", ["mug"], "fight-1")).json().rating).toEqual(first.json().rating);
    const reuse = await fight(a, "carol", ["mug"], "fight-1");
    expect(reuse.statusCode).toBe(422);
  });

  it("players can't pick their own seed: each fight gets a fresh one from the server", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    await defend(b, ["pebble"]);
    const s1 = (await fight(a, "bobby", ["mug"], "k-1")).json().seed;
    const s2 = (await fight(a, "bobby", ["mug"], "k-2")).json().seed;
    expect(s1).not.toBe(s2);
  });

  it("rejects bad fights", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    expect((await fight(a, "bobby", ["mug"], "f-1")).json()).toEqual({ error: "OPPONENT_NOT_FOUND" }); // no defense yet
    await defend(b, ["pebble"]);
    expect((await fight(a, "alice", ["mug"], "f-2")).json()).toEqual({ error: "SELF_FIGHT" });
    expect((await fight(a, "bobby", ["guitar"], "f-3")).json()).toEqual({ error: "NOT_OWNED" });
    expect((await fight(a, "bobby", ["mug"], "")).statusCode).toBe(400);
    expect((await app.inject({ method: "POST", url: "/v1/arena/fights", payload: { opponent: "bobby", team: ["mug"] } })).statusCode).toBe(401);
  });

  it("a defender who sold their team can't be fought", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    const c = await player("carol", []);
    await defend(b, ["pebble"]);
    expect((await app.inject({ method: "GET", url: "/v1/arena/opponents", headers: a })).json().opponents).toHaveLength(1);
    await app.inject({ method: "POST", url: "/v1/orders", headers: { ...b, "idempotency-key": "s" }, payload: { market: "pebble_v1", side: "sell", price: 5, quantity: 1 } });
    await app.inject({ method: "POST", url: "/v1/orders", headers: { ...c, "idempotency-key": "b" }, payload: { market: "pebble_v1", side: "buy", price: 5, quantity: 1 } });
    expect((await fight(a, "bobby", ["mug"], "f-1")).json()).toEqual({ error: "OPPONENT_UNAVAILABLE" });
    expect((await app.inject({ method: "GET", url: "/v1/arena/opponents", headers: a })).json().opponents).toHaveLength(0);
    expect((await me(b)).defenseValid).toBe(false);
  });

  it("enforces the daily fight limit and resets at UTC midnight", async () => {
    await app.close();
    await start({ fightsPerDay: 2 });
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    await defend(b, ["pebble"]);
    expect((await fight(a, "bobby", ["mug"], "d-1")).json().fightsLeftToday).toBe(1);
    expect((await fight(a, "bobby", ["mug"], "d-2")).json().fightsLeftToday).toBe(0);
    expect((await fight(a, "bobby", ["mug"], "d-3")).json()).toEqual({ error: "ARENA_LIMIT_REACHED" });
    clock = new Date("2026-10-20T00:00:01Z");
    expect((await fight(a, "bobby", ["mug"], "d-3")).statusCode).toBe(201);
  });

  it("parallel fights at the limit: exactly the allowance gets through, ratings stay zero-sum", async () => {
    await app.close();
    await start({ fightsPerDay: 3 });
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    await defend(b, ["pebble"]);
    const rs = await Promise.all(Array.from({ length: 8 }, (_, i) => fight(a, "bobby", ["mug"], `p-${i}`)));
    expect(rs.filter((r) => r.statusCode === 201)).toHaveLength(3);
    expect(rs.filter((r) => r.statusCode === 429)).toHaveLength(5);
    expect((await me(a)).rating + (await me(b)).rating).toBe(2000);
  });

  it("only the two players can open a battle", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    const c = await player("carol", []);
    await defend(b, ["pebble"]);
    const id = (await fight(a, "bobby", ["mug"], "f-1")).json().battleId;
    expect((await app.inject({ method: "GET", url: `/v1/arena/fights/${id}`, headers: a })).statusCode).toBe(200);
    expect((await app.inject({ method: "GET", url: `/v1/arena/fights/${id}`, headers: b })).json()).toMatchObject({ attacker: "alice", defender: "bobby", role: "defense" });
    expect((await app.inject({ method: "GET", url: `/v1/arena/fights/${id}`, headers: a })).json()).toMatchObject({ role: "attack" });
    expect((await app.inject({ method: "GET", url: `/v1/arena/fights/${id}`, headers: c })).statusCode).toBe(404);
    expect((await app.inject({ method: "GET", url: "/v1/arena/fights/abc", headers: a })).statusCode).toBe(404);
  });

  it("opponents are matched by rating and show what a fight is worth", async () => {
    const a = await player("alice", ["mug"]);
    for (const [name, rating] of [["bobby", 1010], ["carol", 1600], ["daisy", 990]] as const) {
      const p = await player(name, ["pebble"]);
      await defend(p, ["pebble"]);
      await db.query("UPDATE arena_players SET rating = $2 WHERE player_id = $1", [name, rating]);
    }
    const list = (await app.inject({ method: "GET", url: "/v1/arena/opponents", headers: a })).json().opponents;
    expect(list.map((o: { playerId: string }) => o.playerId)).toEqual(["bobby", "daisy", "carol"]);
    expect(list[2]).toMatchObject({ league: "diamond" });
    expect(list[2].onWin).toBeGreaterThan(list[0].onWin);
    const lb = (await app.inject({ method: "GET", url: "/v1/arena/leaderboard" })).json();
    expect(lb.players[0]).toMatchObject({ rank: 1, playerId: "carol" });
    expect(lb.leagues).toHaveLength(6);
  });

  it("ratings and history survive a restart", async () => {
    const a = await player("alice", ["mug"]);
    const b = await player("bobby", ["pebble"]);
    await defend(b, ["pebble"]);
    const o = (await fight(a, "bobby", ["mug"], "r-1")).json();
    await app.close();
    await start();
    const p = await me(a);
    expect(p.rating).toBe(o.rating.after);
    expect(p.recent[0].battleId).toBe(o.battleId);
    expect((await fight(a, "bobby", ["mug"], "r-1")).headers["idempotent-replayed"]).toBe("true");
  });
});
