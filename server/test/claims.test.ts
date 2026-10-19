import { readFileSync } from "node:fs";
import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { loadCatalog, marketFor } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";

const catalog = loadCatalog();
let db: Db;
let app: FastifyInstance;
let clock: Date;

async function start(perDay = 3) {
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(perDay);
  await claims.load(db);
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, now: () => clock });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  // the command log stamps claims with the database's clock, so tests run on today's date
  clock = new Date();
  await start();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

type Auth = Record<string, string>;

async function login(playerId: string): Promise<Auth> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId } });
  return { authorization: `Bearer ${r.json().token}` };
}

const claim = (auth: Auth, fighterType: string, claimId: string) =>
  app.inject({ method: "POST", url: "/v1/claims/scan", headers: auth, payload: { fighterType, claimId } });

async function owned(auth: Auth, market: string) {
  const me = (await app.inject({ method: "GET", url: "/v1/me", headers: auth })).json();
  return me.holdings.find((h: { market: string }) => h.market === market)?.owned ?? 0;
}

describe("shared catalog", () => {
  it("is the same file the iOS app bundles", () => {
    const shared = readFileSync(new URL("../../catalog/catalog.json", import.meta.url));
    const ios = readFileSync(new URL("../../ios/EverythingFightsKit/Sources/EverythingFightsKit/Resources/catalog.json", import.meta.url));
    expect(ios.equals(shared)).toBe(true);
  });

  it("maps fighter types to markets", () => {
    expect(catalog.types).toHaveLength(30);
    expect(marketFor(catalog, "cactus")).toBe("cactus_v1");
    expect(marketFor(catalog, "dragon")).toBeNull();
  });
});

describe("scan claims", () => {
  it("issues one tradable unit per claim and counts the daily allowance", async () => {
    const a = await login("alice");
    const r = await claim(a, "cactus", "claim-0001");
    expect(r.statusCode).toBe(201);
    expect(r.json()).toMatchObject({ market: "cactus_v1", claimsLeftToday: 2 });
    expect(await owned(a, "cactus_v1")).toBe(1);
    expect((await app.inject({ method: "GET", url: "/v1/me/claims", headers: a })).json()).toEqual({ perDay: 3, leftToday: 2 });
  });

  it("a retried claim is replayed: no second unit, no second use of the allowance", async () => {
    const a = await login("alice");
    await claim(a, "cactus", "claim-0001");
    const again = await claim(a, "cactus", "claim-0001");
    expect(again.statusCode).toBe(201);
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(await owned(a, "cactus_v1")).toBe(1);
    expect(again.json().claimsLeftToday).toBe(2);
  });

  it("reusing a claim id for a different fighter is refused", async () => {
    const a = await login("alice");
    await claim(a, "cactus", "claim-0001");
    const r = await claim(a, "guitar", "claim-0001");
    expect(r.statusCode).toBe(422);
    expect(await owned(a, "guitar_v1")).toBe(0);
  });

  it("enforces the daily limit on the server, and resets at UTC midnight", async () => {
    const a = await login("alice");
    for (let i = 0; i < 3; i++) expect((await claim(a, "mug", `day1-claim-${i}`)).statusCode).toBe(201);
    const over = await claim(a, "mug", "day1-claim-3");
    expect(over.statusCode).toBe(429);
    expect(over.json()).toEqual({ error: "SCAN_LIMIT_REACHED" });
    // a refused claim isn't burned: the same id works tomorrow
    const now = new Date();
    clock = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1, 0, 0, 1));
    expect((await claim(a, "mug", "day1-claim-3")).statusCode).toBe(201);
    expect(await owned(a, "mug_v1")).toBe(4);
  });

  it("limits are per player", async () => {
    const a = await login("alice");
    const b = await login("bobby");
    for (let i = 0; i < 3; i++) await claim(a, "mug", `a-claim-${i}`);
    expect((await claim(b, "mug", "b-claim-0")).statusCode).toBe(201);
  });

  it("parallel claims at the limit: exactly the allowance gets through", async () => {
    const a = await login("alice");
    const results = await Promise.all(Array.from({ length: 8 }, (_, i) => claim(a, "pebble", `race-claim-${i}`)));
    expect(results.filter((r) => r.statusCode === 201)).toHaveLength(3);
    expect(results.filter((r) => r.statusCode === 429)).toHaveLength(5);
    expect(await owned(a, "pebble_v1")).toBe(3);
  });

  it("the allowance survives a server restart", async () => {
    const a = await login("alice");
    await claim(a, "mug", "persist-claim-1");
    await claim(a, "mug", "persist-claim-2");
    await app.close();
    await start();
    const left = (await app.inject({ method: "GET", url: "/v1/me/claims", headers: a })).json().leftToday;
    expect(left).toBe(1);
    // and a retry after the restart is still a replay
    const again = await claim(a, "mug", "persist-claim-1");
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(await owned(a, "mug_v1")).toBe(2);
  });

  it("rejects unknown fighters and bad input", async () => {
    const a = await login("alice");
    expect((await claim(a, "dragon", "claim-xyz-1")).json()).toEqual({ error: "UNKNOWN_FIGHTER" });
    expect((await claim(a, "mug", "short")).statusCode).toBe(400);
    expect((await app.inject({ method: "POST", url: "/v1/claims/scan", payload: { fighterType: "mug", claimId: "claim-noauth" } })).statusCode).toBe(401);
  });

  it("claimed units are immediately tradable", async () => {
    const a = await login("alice");
    const b = await login("bobby");
    await claim(a, "guitar", "trade-claim-1");
    const sell = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: { ...a, "idempotency-key": "s1" },
      payload: { market: "guitar_v1", side: "sell", price: 60, quantity: 1 },
    });
    expect(sell.statusCode).toBe(201);
    const buy = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: { ...b, "idempotency-key": "b1" },
      payload: { market: "guitar_v1", side: "buy", price: 60, quantity: 1 },
    });
    expect(buy.json()).toMatchObject({ orderState: "filled" });
    expect(await owned(b, "guitar_v1")).toBe(1);
  });
});
