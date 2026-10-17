import type { FastifyInstance } from "fastify";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { Exchange } from "../src/service/exchange.js";

const ADMIN = "test-admin-key-0123456789";
let db: Db;
let app: FastifyInstance;

beforeAll(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  const exchange = await Exchange.open(db);
  app = buildApp({ db, exchange, devLogin: true, adminKey: ADMIN, starterCoins: 500 });
  await app.ready();
});

afterAll(async () => {
  await app.close();
  await db.close();
});

async function login(playerId: string): Promise<string> {
  const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId } });
  expect(r.statusCode).toBe(200);
  return r.json().token;
}

const auth = (token: string, key?: string) => ({
  authorization: `Bearer ${token}`,
  ...(key ? { "idempotency-key": key } : {}),
});

async function giveUnits(playerId: string, market: string, amount: number, rewardRef: string) {
  const r = await app.inject({
    method: "POST",
    url: "/v1/admin/issue",
    headers: { "x-admin-key": ADMIN },
    payload: { playerId, kind: "units", market, amount, rewardRef },
  });
  expect(r.statusCode).toBe(201);
}

describe("sessions", () => {
  it("rejects requests without a valid token", async () => {
    expect((await app.inject({ method: "GET", url: "/v1/me" })).statusCode).toBe(401);
    expect((await app.inject({ method: "GET", url: "/v1/me", headers: { authorization: "Bearer nope-nope-nope-nope-nope" } })).statusCode).toBe(401);
  });

  it("new players get starter coins exactly once, however often they log in", async () => {
    const t1 = await login("alice");
    await login("alice");
    const me = (await app.inject({ method: "GET", url: "/v1/me", headers: auth(t1) })).json();
    expect(me.coins).toEqual({ owned: 500, reserved: 0, available: 500 });
  });

  it("rejects bad player ids and system names", async () => {
    for (const playerId of ["x", "SYSTEM_FEES", "has space", "a".repeat(65)]) {
      const r = await app.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId } });
      expect(r.statusCode).toBe(400);
    }
  });

  it("logout revokes the token", async () => {
    const t = await login("temp_user");
    await app.inject({ method: "POST", url: "/v1/logout", headers: auth(t) });
    expect((await app.inject({ method: "GET", url: "/v1/me", headers: auth(t) })).statusCode).toBe(401);
  });
});

describe("trading over HTTP", () => {
  it("the worked example: sell 3 at 40, buy 2 up to 45 -> 2 trade at 40", async () => {
    const seller = await login("seller1");
    const buyer = await login("buyer1");
    await giveUnits("seller1", "cactus_v1", 3, "discovery-1");

    const s = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: auth(seller, "s-1"),
      payload: { market: "cactus_v1", side: "sell", price: 40, quantity: 3 },
    });
    expect(s.statusCode).toBe(201);

    const b = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: auth(buyer, "b-1"),
      payload: { market: "cactus_v1", side: "buy", price: 45, quantity: 2 },
    });
    expect(b.statusCode).toBe(201);
    expect(b.json()).toMatchObject({ orderState: "filled", filledQty: 2, remainingQty: 0 });

    const me = (await app.inject({ method: "GET", url: "/v1/me", headers: auth(buyer) })).json();
    expect(me.coins.owned).toBe(420);
    expect(me.holdings).toEqual([{ market: "cactus_v1", owned: 2, reserved: 0, available: 2 }]);

    const market = (await app.inject({ method: "GET", url: "/v1/markets/cactus_v1" })).json();
    expect(market.asks).toEqual([{ price: 40, quantity: 1, orders: 1 }]);
    expect(market.recentTrades[0]).toMatchObject({ price: 40, quantity: 2 });
    // market data never reveals who traded
    expect(JSON.stringify(market)).not.toMatch(/seller1|buyer1/);
  });

  it("requires an idempotency key, and a retry with it is replayed, not repeated", async () => {
    const t = await login("retry_user");
    const order = { market: "guitar_v1", side: "buy", price: 10, quantity: 2 };
    expect((await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t), payload: order })).statusCode).toBe(400);

    const first = await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t, "k-1"), payload: order });
    const again = await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t, "k-1"), payload: order });
    expect(again.statusCode).toBe(201);
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(again.json()).toEqual(first.json());

    const changed = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: auth(t, "k-1"),
      payload: { ...order, price: 11 },
    });
    expect(changed.statusCode).toBe(422);
    expect(changed.json()).toEqual({ error: "REQUEST_KEY_REUSED" });

    const me = (await app.inject({ method: "GET", url: "/v1/me", headers: auth(t) })).json();
    expect(me.openOrders).toHaveLength(1);
  });

  it("the body cannot choose the account; you can't cancel someone else's order", async () => {
    const victim = await login("victim");
    const attacker = await login("attacker");
    const v = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: auth(victim, "v-1"),
      payload: { market: "guitar_v1", side: "buy", price: 5, quantity: 1 },
    });
    const forged = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: auth(attacker, "a-1"),
      payload: { market: "guitar_v1", side: "buy", price: 5, quantity: 1, accountId: "victim" },
    });
    expect(forged.statusCode).toBe(400); // unknown field rejected

    const cancel = await app.inject({ method: "DELETE", url: `/v1/orders/${v.json().orderId}`, headers: auth(attacker, "a-2") });
    expect(cancel.statusCode).toBe(404);
    const mine = await app.inject({ method: "DELETE", url: `/v1/orders/${v.json().orderId}`, headers: auth(victim, "v-2") });
    expect(mine.statusCode).toBe(200);
    expect(mine.json()).toMatchObject({ orderState: "canceled", releasedQty: 1 });
  });

  it("maps engine rejections to sensible status codes", async () => {
    const t = await login("poor_user");
    const r1 = await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t, "p-1"), payload: { market: "cactus_v1", side: "buy", price: 1000, quantity: 1 } });
    expect(r1.statusCode).toBe(409);
    expect(r1.json()).toEqual({ error: "INSUFFICIENT_COINS" });
    const r2 = await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t, "p-2"), payload: { market: "Cactus", side: "buy", price: 1, quantity: 1 } });
    expect(r2.statusCode).toBe(400);
    const r3 = await app.inject({ method: "POST", url: "/v1/orders", headers: auth(t, "p-3"), payload: { market: "cactus_v1", side: "buy", price: 1.5, quantity: 1 } });
    expect(r3.statusCode).toBe(400);
  });
});

describe("events feed", () => {
  it("shows only the caller's events, with a cursor, without other players' ids", async () => {
    const s = await login("ev_seller");
    const b = await login("ev_buyer");
    await giveUnits("ev_seller", "lamp_v1", 1, "lamp-1");
    await app.inject({ method: "POST", url: "/v1/orders", headers: auth(s, "e-1"), payload: { market: "lamp_v1", side: "sell", price: 7, quantity: 1 } });
    await app.inject({ method: "POST", url: "/v1/orders", headers: auth(b, "e-2"), payload: { market: "lamp_v1", side: "buy", price: 7, quantity: 1 } });

    const feed = (await app.inject({ method: "GET", url: "/v1/me/events", headers: auth(b) })).json();
    const types = feed.events.map((e: { type: string }) => e.type);
    expect(types).toEqual(["CoinsIssued", "OrderAccepted", "TradeExecuted"]);
    expect(JSON.stringify(feed)).not.toContain("ev_seller");

    const later = (await app.inject({ method: "GET", url: `/v1/me/events?after=${feed.cursor}`, headers: auth(b) })).json();
    expect(later.events).toEqual([]);
  });
});

describe("admin issuance", () => {
  it("requires the admin key and never mints the same reward twice", async () => {
    const payload = { playerId: "alice", kind: "coins", amount: 50, rewardRef: "daily-1" };
    expect((await app.inject({ method: "POST", url: "/v1/admin/issue", payload })).statusCode).toBe(401);
    expect((await app.inject({ method: "POST", url: "/v1/admin/issue", headers: { "x-admin-key": "wrong" }, payload })).statusCode).toBe(401);

    const ok = await app.inject({ method: "POST", url: "/v1/admin/issue", headers: { "x-admin-key": ADMIN }, payload });
    expect(ok.statusCode).toBe(201);
    const dup = await app.inject({ method: "POST", url: "/v1/admin/issue", headers: { "x-admin-key": ADMIN }, payload });
    expect(dup.headers["idempotent-replayed"]).toBe("true");

    const t = await login("alice");
    expect((await app.inject({ method: "GET", url: "/v1/me", headers: auth(t) })).json().coins.owned).toBe(550);
  });
});
