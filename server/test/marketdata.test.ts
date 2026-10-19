import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";
import { bucketize } from "../src/service/marketdata.js";

const catalog = loadCatalog();
let db: Db;
let app: FastifyInstance;

type Auth = Record<string, string>;

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(50);
  await claims.load(db);
  app = buildApp({ db, exchange, devLogin: true, catalog, claims });
  await app.ready();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

async function login(playerId: string): Promise<Auth> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId } });
  return { authorization: `Bearer ${r.json().token}` };
}

let n = 0;
async function claim(a: Auth, fighterType: string) {
  const r = await app.inject({
    method: "POST",
    url: "/v1/claims/scan",
    headers: a,
    payload: { fighterType, claimId: `md-claim-${++n}` },
  });
  expect(r.statusCode).toBe(201);
}

async function order(a: Auth, market: string, side: "buy" | "sell", price: number, quantity = 1) {
  const r = await app.inject({
    method: "POST",
    url: "/v1/orders",
    headers: { ...a, "idempotency-key": `md-order-${++n}` },
    payload: { market, side, price, quantity },
  });
  expect(r.statusCode).toBe(201);
  return r.json();
}

/** Seller rests one unit at each price; buyer lifts it. Trades print at 60, 70, 65. */
async function tradeThree() {
  const s = await login("seller");
  const b = await login("buyer");
  for (let i = 0; i < 3; i++) await claim(s, "cactus");
  for (const p of [60, 70, 65]) {
    await order(s, "cactus_v1", "sell", p);
    expect((await order(b, "cactus_v1", "buy", p)).orderState).toBe("filled");
  }
  return { s, b };
}

describe("price history", () => {
  it("builds OHLC candles from real trades", async () => {
    await tradeThree();
    const r = await app.inject({ method: "GET", url: "/v1/markets/cactus_v1/history?bucket=300&limit=12" });
    expect(r.statusCode).toBe(200);
    const last = r.json().candles.at(-1);
    expect(last).toMatchObject({ open: 60, high: 70, low: 60, close: 65, volume: 3, trades: 3 });
  });

  it("a market with no trades has no candles", async () => {
    const r = await app.inject({ method: "GET", url: "/v1/markets/mug_v1/history" });
    expect(r.json()).toEqual({ market: "mug_v1", bucket: 3600, candles: [] });
  });

  it("only allows chart-sized buckets", async () => {
    const r = await app.inject({ method: "GET", url: "/v1/markets/cactus_v1/history?bucket=7" });
    expect(r.statusCode).toBe(400);
    expect(r.json().error).toBe("BAD_BUCKET");
  });

  it("older trades carry their close into empty buckets", async () => {
    await tradeThree();
    await db.query("UPDATE trades SET executed_at = now() - interval '3 hours'");
    const c = (await app.inject({ method: "GET", url: "/v1/markets/cactus_v1/history?bucket=3600&limit=6" })).json().candles;
    expect(c.length).toBe(4); // the trade hour and the three since
    expect(c[0]).toMatchObject({ close: 65, volume: 3 });
    for (const x of c.slice(1)) expect(x).toMatchObject({ open: 65, close: 65, volume: 0 });
  });

  it("bucketize: gaps carry the previous close; nothing before the first trade", () => {
    const rows = [
      { market: "m", price: 10, quantity: 1, t: 1000 },
      { market: "m", price: 14, quantity: 2, t: 1010 },
      { market: "m", price: 9, quantity: 1, t: 1300 },
    ];
    const out = bucketize(rows, 800, 1400, 100, null);
    expect(out.map((c) => c.t)).toEqual([1000, 1100, 1200, 1300, 1400]);
    expect(out[0]).toMatchObject({ open: 10, high: 14, low: 10, close: 14, volume: 3 });
    expect(out[1]).toMatchObject({ open: 14, close: 14, volume: 0 });
    expect(out[4]).toMatchObject({ close: 9, volume: 0 });
    // with a known prior close, the series starts at the window's first bucket
    expect(bucketize([], 800, 1000, 100, 7).map((c) => c.close)).toEqual([7, 7, 7]);
  });
});

describe("market overview", () => {
  it("lists every catalog market with price, change, volume, spread and sparkline", async () => {
    const { s, b } = await tradeThree();
    await claim(s, "cactus");
    await order(s, "cactus_v1", "sell", 80);
    await order(b, "cactus_v1", "buy", 50);
    const markets = (await app.inject({ method: "GET", url: "/v1/markets" })).json().markets;
    expect(markets).toHaveLength(30);
    const cactus = markets.find((m: { market: string }) => m.market === "cactus_v1");
    expect(cactus).toMatchObject({ last: 65, volume24h: 3, bestBid: 50, bestAsk: 80, change24h: 8.3 });
    // the sparkline starts at the first trade (this hour)
    expect(cactus.spark).toEqual([65]);
    const mug = markets.find((m: { market: string }) => m.market === "mug_v1");
    expect(mug).toMatchObject({ last: null, change24h: null, volume24h: 0, spark: [] });
  });

  it("24h change is measured against the last price before the window", async () => {
    await tradeThree();
    // the 60 trade happened two days ago
    await db.query("UPDATE trades SET executed_at = now() - interval '2 days' WHERE price = 60");
    const cactus = (await app.inject({ method: "GET", url: "/v1/markets" })).json().markets
      .find((m: { market: string }) => m.market === "cactus_v1");
    expect(cactus).toMatchObject({ last: 65, volume24h: 2, change24h: 8.3 });
    // a trade before the window gives the sparkline a full 24 hours, starting at its price
    expect(cactus.spark).toHaveLength(24);
    expect(cactus.spark[0]).toBe(60);
    expect(cactus.spark.at(-1)).toBe(65);
  });
});

describe("leaderboard", () => {
  it("ranks by distinct fighters, then units; ties share a rank; system accounts excluded", async () => {
    const a = await login("alice");
    const b = await login("bobby");
    const c = await login("carla");
    await claim(a, "cactus");
    await claim(a, "mug");
    await claim(b, "cactus");
    await claim(b, "guitar");
    await claim(c, "pebble");
    await claim(c, "pebble");
    await claim(c, "pebble");
    await login("nobody");
    const r = (await app.inject({ method: "GET", url: "/v1/leaderboard" })).json();
    expect(r.players).toEqual([
      { rank: 1, playerId: "alice", fighters: 2, units: 2 },
      { rank: 1, playerId: "bobby", fighters: 2, units: 2 },
      { rank: 3, playerId: "carla", fighters: 1, units: 3 },
    ]);
    expect(r.me).toBeNull();
  });

  it("signed-in players see their own row even outside the top", async () => {
    const a = await login("alice");
    const z = await login("zed");
    await claim(a, "cactus");
    await claim(a, "mug");
    await claim(z, "cactus");
    const r = (await app.inject({ method: "GET", url: "/v1/leaderboard?limit=1", headers: z })).json();
    expect(r.players.map((p: { playerId: string }) => p.playerId)).toEqual(["alice"]);
    expect(r.me).toEqual({ rank: 2, playerId: "zed", fighters: 1, units: 1 });
  });

  it("selling everything takes you off the board", async () => {
    const { s } = await tradeThree();
    const r = (await app.inject({ method: "GET", url: "/v1/leaderboard", headers: s })).json();
    expect(r.players.map((p: { playerId: string }) => p.playerId)).toEqual(["buyer"]);
    expect(r.me).toBeNull();
  });
});
