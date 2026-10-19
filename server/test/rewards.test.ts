import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { Arena } from "../src/service/arena.js";
import { ClaimLedger } from "../src/service/claims.js";
import { DailyRewards } from "../src/service/rewards.js";
import { Exchange } from "../src/service/exchange.js";

const catalog = loadCatalog();
const CYCLE = catalog.dailyRewards!;
let db: Db;
let app: FastifyInstance;
let clock: Date;

async function start() {
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(100);
  await claims.load(db);
  const rewards = new DailyRewards(exchange, CYCLE);
  await rewards.load(db);
  const arena = new Arena(db, catalog, (p, m) => exchange.state.holding(p, m).owned, () => clock);
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, arena, rewards, now: () => clock });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  clock = new Date("2026-10-19T08:00:00Z");
  await start();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

type Auth = Record<string, string>;
async function login(id: string): Promise<Auth> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId: id } });
  return { authorization: `Bearer ${r.json().token}` };
}
const coins = async (a: Auth) => (await app.inject({ method: "GET", url: "/v1/me", headers: a })).json().coins.owned;
const claim = (a: Auth) => app.inject({ method: "POST", url: "/v1/rewards/daily", headers: a });
const status = async (a: Auth) => (await app.inject({ method: "GET", url: "/v1/rewards/daily", headers: a })).json();
const nextDay = (days = 1) => (clock = new Date(clock.getTime() + days * 86_400_000));

describe("daily rewards", () => {
  it("pays once a day, and a retry pays nothing more", async () => {
    const a = await login("alice");
    expect(await status(a)).toMatchObject({ claimedToday: false, streak: 0, todayAmount: CYCLE[0], cycleIndex: 0 });
    const first = await claim(a);
    expect(first.statusCode).toBe(201);
    expect(first.json()).toMatchObject({ claimedToday: true, streak: 1 });
    expect(await coins(a)).toBe(500 + CYCLE[0]!);
    const again = await claim(a);
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(await coins(a)).toBe(500 + CYCLE[0]!);
  });

  it("climbs with the streak, loops weekly, and resets after a missed day", async () => {
    const a = await login("alice");
    let total = 0;
    for (let d = 0; d < 9; d++) {
      const s = (await claim(a)).json();
      expect(s.streak).toBe(d + 1);
      expect(s.todayAmount).toBe(CYCLE[d % CYCLE.length]);
      total += s.todayAmount;
      nextDay();
    }
    expect(await coins(a)).toBe(500 + total);
    nextDay(); // skipped a day
    const s = (await claim(a)).json();
    expect(s.streak).toBe(1);
    expect(s.todayAmount).toBe(CYCLE[0]);
  });

  it("parallel claims pay exactly once", async () => {
    const a = await login("alice");
    await Promise.all(Array.from({ length: 6 }, () => claim(a)));
    expect(await coins(a)).toBe(500 + CYCLE[0]!);
  });

  it("the streak survives a restart", async () => {
    const a = await login("alice");
    await claim(a);
    nextDay();
    await claim(a);
    await app.close();
    await start();
    nextDay();
    expect(await status(a)).toMatchObject({ claimedToday: false, streak: 2, todayAmount: CYCLE[2] });
  });

  it("needs a session", async () => {
    expect((await app.inject({ method: "POST", url: "/v1/rewards/daily" })).statusCode).toBe(401);
  });
});

describe("activity feed", () => {
  it("mixes rewards, trades and arena fights, newest first, from your side", async () => {
    const a = await login("alice");
    const b = await login("bobby");
    await claim(a);
    await app.inject({ method: "POST", url: "/v1/claims/scan", headers: a, payload: { fighterType: "mug", claimId: "claim-a-mug-1" } });
    await app.inject({ method: "POST", url: "/v1/claims/scan", headers: b, payload: { fighterType: "cat", claimId: "claim-b-cat-1" } });
    await app.inject({ method: "PUT", url: "/v1/arena/defense", headers: b, payload: { team: ["cat"] } });
    await app.inject({ method: "POST", url: "/v1/arena/fights", headers: { ...a, "idempotency-key": "f1" }, payload: { opponent: "bobby", team: ["mug"] } });
    await app.inject({ method: "POST", url: "/v1/orders", headers: { ...a, "idempotency-key": "s1" }, payload: { market: "mug_v1", side: "sell", price: 30, quantity: 1 } });
    await app.inject({ method: "POST", url: "/v1/orders", headers: { ...b, "idempotency-key": "b1" }, payload: { market: "mug_v1", side: "buy", price: 30, quantity: 1 } });

    const items = (await app.inject({ method: "GET", url: "/v1/me/activity", headers: a })).json().items;
    const kinds = items.map((i: { kind: string }) => i.kind);
    expect(kinds).toContain("trade");
    expect(kinds).toContain("arena");
    expect(items.filter((i: { kind: string }) => i.kind === "reward").map((i: { source: string }) => i.source).sort()).toEqual(["daily", "scan", "starter"]);
    expect(items.find((i: { kind: string }) => i.kind === "trade")).toMatchObject({ side: "sell", market: "mug_v1", price: 30 });
    expect(items.find((i: { kind: string }) => i.kind === "arena")).toMatchObject({ role: "attack", opponent: "bobby" });
    expect(items.map((i: { at: string }) => i.at)).toEqual([...items.map((i: { at: string }) => i.at)].sort().reverse());

    const bobs = (await app.inject({ method: "GET", url: "/v1/me/activity", headers: b })).json().items;
    expect(bobs.find((i: { kind: string }) => i.kind === "arena")).toMatchObject({ role: "defense", opponent: "alice" });
    expect(bobs.find((i: { kind: string }) => i.kind === "trade")).toMatchObject({ side: "buy" });
    // nobody else's ids leak into your feed
    expect(JSON.stringify(bobs)).not.toContain("carol");
  });
});
