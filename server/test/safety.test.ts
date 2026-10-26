import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";
import { Offers } from "../src/service/offers.js";
import { Safety } from "../src/service/safety.js";
import { TextGuard } from "../src/service/textguard.js";

const catalog = loadCatalog();
let db: Db;
let app: FastifyInstance | undefined;
let ms = 0;

async function start(rate?: { perMinute: number; anonymousPerMinute: number }) {
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(1000);
  await claims.load(db);
  const safety = new Safety(db, (id) => exchange.state.accounts.has(id), 3);
  const offers = new Offers(db, exchange, catalog, undefined, { maxPerDay: 4, maxOpen: 50 }, { safety, notes: new TextGuard(["scammer"]) });
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, offers, safety, adminKey: "admin-key-1234567890",
    rateLimit: rate ? { ...rate, now: () => ms } : undefined });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  ms = 0;
});

afterEach(async () => {
  await app?.close();
  app = undefined;
  await db.close();
});

type Auth = Record<string, string>;
let n = 0;
async function player(id: string, fighters: string[] = []): Promise<Auth> {
  const r = await app!.inject({ method: "POST", url: "/v1/dev/login", payload: { playerId: id } });
  const auth = { authorization: `Bearer ${r.json().token}` };
  for (const f of fighters) {
    await app!.inject({ method: "POST", url: "/v1/claims/scan", headers: auth, payload: { fighterType: f, claimId: `claim-${id}-${n++}` } });
  }
  return auth;
}
const offer = (a: Auth, body: object) =>
  app!.inject({ method: "POST", url: "/v1/offers", headers: { ...a, "idempotency-key": `k${n++}` }, payload: body });
const simple = (to: string, note = "") => ({ to, give: { coins: 1, fighters: {} }, want: { coins: 0, fighters: {} }, note });

describe("text guard", () => {
  const g = new TextGuard(["scammer"]);
  it("lets normal notes through", () => {
    for (const t of ["need a cat for my set 🙏", "fair? 2 for 1", "gg, good trade", "lvl 5 cactus"]) expect(g.check(t)).toBeNull();
  });
  it("stops links, contact info and banned words", () => {
    expect(g.check("dm me at discord.gg/abc")).toBe("LINK");
    expect(g.check("https://free-coins")).toBe("LINK");
    expect(g.check("mail me bob@example.com")).toBe("CONTACT");
    expect(g.check("text 555 123 4567")).toBe("CONTACT");
    expect(g.check("add @coin_king")).toBe("CONTACT");
    expect(g.check("you S.C.A.M.M.E.R")).toBe("BLOCKED_WORD");
    expect(g.check("x".repeat(141))).toBe("TOO_LONG");
  });
});

describe("blocks, reports and offer limits", () => {
  beforeEach(() => start());

  it("a block stops offers both ways and looks like a missing player", async () => {
    const alice = await player("alice");
    const bob = await player("bob");
    expect((await offer(alice, simple("bob"))).statusCode).toBe(201);
    const pending = (await offer(alice, simple("bob"))).json();
    expect((await app!.inject({ method: "PUT", url: "/v1/blocks/alice", headers: bob })).statusCode).toBe(204);
    expect((await offer(alice, simple("bob"))).json()).toEqual({ error: "PLAYER_NOT_FOUND" });
    expect((await offer(bob, simple("alice"))).json()).toEqual({ error: "PLAYER_NOT_FOUND" });
    expect((await app!.inject({ method: "POST", url: `/v1/offers/${pending.id}/accept`, headers: bob })).json()).toEqual({ error: "OFFER_NOT_OPEN" });
    expect((await app!.inject({ method: "GET", url: "/v1/blocks", headers: bob })).json()).toEqual({ blocked: ["alice"] });
    await app!.inject({ method: "DELETE", url: "/v1/blocks/alice", headers: bob });
    expect((await offer(alice, simple("bob"))).statusCode).toBe(201);
    expect((await app!.inject({ method: "PUT", url: "/v1/blocks/bob", headers: bob })).statusCode).toBe(400);
    expect((await app!.inject({ method: "PUT", url: "/v1/blocks/ghost", headers: bob })).statusCode).toBe(404);
  });

  it("notes with links or contact info are refused", async () => {
    const alice = await player("alice");
    await player("bob");
    expect((await offer(alice, simple("bob", "trade on discord.gg/x"))).json()).toEqual({ error: "NOTE_NOT_ALLOWED" });
    expect((await offer(alice, simple("bob", "good deal"))).statusCode).toBe(201);
  });

  it("caps offers per day", async () => {
    const alice = await player("alice");
    await player("bob");
    for (let i = 0; i < 4; i++) expect((await offer(alice, simple("bob"))).statusCode).toBe(201);
    expect((await offer(alice, simple("bob"))).json()).toEqual({ error: "OFFER_LIMIT_REACHED" });
  });

  it("reports are stored, limited, and visible to moderators only", async () => {
    const alice = await player("alice");
    await player("bob");
    const rep = (body: object) => app!.inject({ method: "POST", url: "/v1/reports", headers: alice, payload: body });
    expect((await rep({ player: "bob", reason: "scam", detail: "fake offer" })).statusCode).toBe(201);
    expect((await rep({ player: "bob", reason: "rude" })).statusCode).toBe(400);
    expect((await rep({ player: "alice", reason: "other" })).statusCode).toBe(400);
    await rep({ player: "bob", reason: "offensive" });
    await rep({ player: "bob", reason: "scam" });
    expect((await rep({ player: "bob", reason: "scam" })).json()).toEqual({ error: "TOO_MANY_REPORTS" });
    expect((await app!.inject({ method: "GET", url: "/v1/admin/reports" })).statusCode).toBe(401);
    const mod = await app!.inject({ method: "GET", url: "/v1/admin/reports", headers: { "x-admin-key": "admin-key-1234567890" } });
    expect(mod.json().players[0]).toMatchObject({ player: "bob", reports: 3 });
    expect(mod.json().players[0].reasons.sort()).toEqual(["offensive", "scam"]);
  });
});

describe("rate limits", () => {
  it("allows a burst, then 429 with Retry-After, then recovers", async () => {
    await start({ perMinute: 5, anonymousPerMinute: 3 });
    const get = () => app!.inject({ method: "GET", url: "/v1/markets" });
    for (let i = 0; i < 3; i++) expect((await get()).statusCode).toBe(200);
    const blocked = await get();
    expect(blocked.statusCode).toBe(429);
    expect(Number(blocked.headers["retry-after"])).toBeGreaterThan(0);
    expect((await app!.inject({ method: "GET", url: "/healthz" })).statusCode).toBe(200);
    ms += 60_000;
    expect((await get()).statusCode).toBe(200);
  });

  it("signed-in players get their own bucket", async () => {
    await start({ perMinute: 5, anonymousPerMinute: 100 });
    const a = await player("alice");
    const me = () => app!.inject({ method: "GET", url: "/v1/me", headers: a });
    for (let i = 0; i < 5; i++) expect((await me()).statusCode).toBe(200);
    expect((await me()).statusCode).toBe(429);
    expect((await app!.inject({ method: "GET", url: "/v1/markets" })).statusCode).toBe(200);
  });

  it("making up a new token every time doesn't get around it", async () => {
    await start({ perMinute: 5, anonymousPerMinute: 3 });
    const codes: number[] = [];
    for (let i = 0; i < 30; i++) {
      const r = await app!.inject({ method: "GET", url: "/v1/markets", headers: { authorization: `Bearer fake-${i}` } });
      codes.push(r.statusCode);
    }
    expect(codes.filter((c) => c === 429).length).toBeGreaterThan(0);
    expect(codes.filter((c) => c !== 429).length).toBeLessThanOrEqual(20);
  });
});
