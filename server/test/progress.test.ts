import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { type Catalog, loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { Arena, type ArenaConfig } from "../src/service/arena.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";
import { Seasons } from "../src/service/seasons.js";
import { CollectionSets } from "../src/service/sets.js";

const catalog = loadCatalog() as Catalog & { arena: ArenaConfig };
const season = catalog.arena.season!;
let db: Db;
let app: FastifyInstance;
let clock: Date;
let seeds = 1n;

async function start() {
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(1000);
  await claims.load(db);
  const arena = new Arena(db, catalog, (p, m) => exchange.state.holding(p, m).owned, () => clock, () => (seeds += 7919n));
  const seasons = new Seasons(db, exchange, season, catalog.arena.leagues, catalog.arena.startRating, () => clock);
  const sets = new CollectionSets(db, exchange, catalog);
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, arena, seasons, sets, now: () => clock });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  // Wednesday of season 42
  clock = new Date("2026-10-21T12:00:00Z");
  await start();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

type Auth = Record<string, string>;
let n = 0;
async function player(id: string, fighters: string[] = []): Promise<Auth> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId: id } });
  const auth = { authorization: `Bearer ${r.json().token}` };
  for (const f of fighters) {
    const c = await app.inject({ method: "POST", url: "/v1/claims/scan", headers: auth, payload: { fighterType: f, claimId: `claim-${id}-${n++}` } });
    expect(c.statusCode).toBe(201);
  }
  return auth;
}
const coins = async (a: Auth) => (await app.inject({ method: "GET", url: "/v1/me", headers: a })).json().coins.owned;
const get = async (a: Auth, url: string) => (await app.inject({ method: "GET", url, headers: a })).json();
const post = (a: Auth, url: string) => app.inject({ method: "POST", url, headers: a });

describe("arena seasons", () => {
  it("numbers weeks from the epoch", () => {
    const s = new Seasons(db, null as never, season, catalog.arena.leagues, 1000);
    expect(s.numberAt(new Date("2026-01-04T23:59:59Z"))).toBe(0);
    expect(s.numberAt(new Date("2026-01-05T00:00:00Z"))).toBe(1);
    expect(s.numberAt(new Date("2026-01-12T00:00:00Z"))).toBe(2);
    expect(s.window(2)).toEqual({ number: 2, startsAt: "2026-01-12T00:00:00.000Z", endsAt: "2026-01-19T00:00:00.000Z" });
  });

  it("pays last season's league once you've played enough, and only once", async () => {
    const team = ["mug", "spoon", "kettle"];
    const a = await player("alice", team);
    const b = await player("bob", team);
    await app.inject({ method: "PUT", url: "/v1/arena/defense", headers: b, payload: { team } });
    for (let i = 0; i < season.minFights; i++) {
      const r = await app.inject({ method: "POST", url: "/v1/arena/fights", headers: { ...a, "idempotency-key": `f${i}` }, payload: { opponent: "bob", team } });
      expect(r.statusCode).toBe(201);
    }
    const now = await get(a, "/v1/arena/season");
    expect(now.current.fights).toBe(season.minFights);
    expect(now.current.eligible).toBe(true);
    expect((await post(a, "/v1/arena/season/claim")).statusCode).toBe(409); // last season: didn't play

    clock = new Date("2026-10-27T09:00:00Z"); // next week
    const st = await get(a, "/v1/arena/season");
    expect(st.last).toMatchObject({ eligible: true, claimed: false, fights: season.minFights });
    const before = await coins(a);
    const c = await post(a, "/v1/arena/season/claim");
    expect(c.statusCode).toBe(201);
    expect(c.json().reward).toBe(season.rewards[st.last.league]);
    expect(await coins(a)).toBe(before + c.json().reward);
    const again = await post(a, "/v1/arena/season/claim");
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(await coins(a)).toBe(before + c.json().reward);
    expect((await get(a, "/v1/arena/season")).last.claimed).toBe(true);

    // bob only defended, so he didn't qualify
    expect((await post(b, "/v1/arena/season/claim")).json()).toEqual({ error: "NOT_ELIGIBLE" });
  });
});

describe("collection sets", () => {
  const kitchen = catalog.types.filter((t) => t.set === "kitchen").map((t) => t.id);

  it("tracks progress and pays a finished set once", async () => {
    const a = await player("alice", kitchen.slice(0, 5));
    let s = (await get(a, "/v1/sets")).sets.find((x: { id: string }) => x.id === "kitchen");
    expect(s).toMatchObject({ owned: 5, total: 6, complete: false, claimed: false, reward: 150 });
    expect((await post(a, "/v1/sets/kitchen/claim")).json()).toEqual({ error: "SET_INCOMPLETE" });

    await player("alice", kitchen.slice(5));
    const before = await coins(a);
    const c = await post(a, "/v1/sets/kitchen/claim");
    expect(c.statusCode).toBe(201);
    expect(await coins(a)).toBe(before + 150);
    expect((await post(a, "/v1/sets/kitchen/claim")).headers["idempotent-replayed"]).toBe("true");
    expect(await coins(a)).toBe(before + 150);
    s = (await get(a, "/v1/sets")).sets.find((x: { id: string }) => x.id === "kitchen");
    expect(s.claimed).toBe(true);
  });

  it("unknown sets are 404", async () => {
    const a = await player("alice");
    expect((await post(a, "/v1/sets/garage/claim")).statusCode).toBe(404);
  });
});
