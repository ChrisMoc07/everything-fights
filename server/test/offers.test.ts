import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";
import { Offers } from "../src/service/offers.js";

const catalog = loadCatalog();
let db: Db;
let app: FastifyInstance;
let exchange: Exchange;
let clock: Date;

async function start() {
  exchange = await Exchange.open(db);
  const claims = new ClaimLedger(1000);
  await claims.load(db);
  const offers = new Offers(db, exchange, catalog, () => clock, { maxOpen: 3 });
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, offers, now: () => clock });
  await app.ready();
}

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  clock = new Date("2026-10-19T12:00:00Z");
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

const offer = (a: Auth, body: object, k = `o${n++}`) =>
  app.inject({ method: "POST", url: "/v1/offers", headers: { ...a, "idempotency-key": k }, payload: body });
const act = (a: Auth, id: number, what: string) => app.inject({ method: "POST", url: `/v1/offers/${id}/${what}`, headers: a });
const me = async (a: Auth) => (await app.inject({ method: "GET", url: "/v1/me", headers: a })).json();
const owned = async (a: Auth, fighter: string) =>
  (await me(a)).holdings.find((h: { market: string }) => h.market === `${fighter}_v1`)?.owned ?? 0;
const list = async (a: Auth) => (await app.inject({ method: "GET", url: "/v1/offers", headers: a })).json();

const catForMugs = { to: "bob", give: { coins: 0, fighters: { mug: 2 } }, want: { coins: 0, fighters: { cat: 1 } }, note: "fair?" };

describe("trade offers", () => {
  it("accepting swaps both sides in one go", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    const bob = await player("bob", ["cat"]);
    const made = await offer(alice, catForMugs);
    expect(made.statusCode).toBe(201);
    const o = made.json();
    expect(o).toMatchObject({ from: "alice", to: "bob", status: "open", note: "fair?" });

    expect((await list(bob)).incoming[0].id).toBe(o.id);
    expect((await list(alice)).outgoing[0].id).toBe(o.id);

    const ok = await act(bob, o.id, "accept");
    expect(ok.statusCode).toBe(200);
    expect(ok.json().status).toBe("accepted");
    expect(await owned(bob, "mug")).toBe(2);
    expect(await owned(bob, "cat")).toBe(0);
    expect(await owned(alice, "cat")).toBe(1);
    expect(await owned(alice, "mug")).toBe(0);

    const feed = (await app.inject({ method: "GET", url: "/v1/me/activity", headers: alice })).json().items;
    expect(feed.find((i: { kind: string }) => i.kind === "swap")).toMatchObject({ kind: "swap", with: "bob", gave: { fighters: { mug: 2 } }, got: { fighters: { cat: 1 } } });

    // retry is harmless
    const again = await act(bob, o.id, "accept");
    expect(again.headers["idempotent-replayed"]).toBe("true");
    expect(await owned(bob, "mug")).toBe(2);
  });

  it("coins can sweeten a deal", async () => {
    const alice = await player("alice", ["mug"]);
    const bob = await player("bob", ["cat"]);
    const o = (await offer(alice, { to: "bob", give: { coins: 120, fighters: { mug: 1 } }, want: { coins: 0, fighters: { cat: 1 } } })).json();
    await act(bob, o.id, "accept");
    expect((await me(bob)).coins.owned).toBe(500 + 120);
    expect((await me(alice)).coins.owned).toBe(500 - 120);
    const recon = await db.query("SELECT * FROM recon_ledger_balances");
    expect(recon.rows).toEqual([]);
  });

  it("only the receiver can accept or decline, only the sender can cancel", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    const bob = await player("bob", ["cat"]);
    const carol = await player("carol");
    const o = (await offer(alice, catForMugs)).json();
    expect((await act(alice, o.id, "accept")).statusCode).toBe(404);
    expect((await act(carol, o.id, "accept")).statusCode).toBe(404);
    expect((await act(bob, o.id, "cancel")).statusCode).toBe(404);
    expect((await act(bob, o.id, "decline")).json().status).toBe("declined");
    expect((await act(bob, o.id, "accept")).json()).toEqual({ error: "OFFER_NOT_OPEN" });

    const o2 = (await offer(alice, catForMugs)).json();
    expect((await act(alice, o2.id, "cancel")).json().status).toBe("canceled");
    expect((await act(bob, o2.id, "accept")).statusCode).toBe(409);
  });

  it("refuses at accept time if either side no longer has the goods", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    const bob = await player("bob", ["cat"]);
    const o = (await offer(alice, catForMugs)).json();
    // alice locks a mug in a sell order after making the offer
    const sell = await app.inject({
      method: "POST",
      url: "/v1/orders",
      headers: { ...alice, "idempotency-key": "sell" },
      payload: { market: "mug_v1", side: "sell", price: 99, quantity: 1 },
    });
    expect(sell.statusCode).toBe(201);
    const r = await act(bob, o.id, "accept");
    expect(r.json()).toEqual({ error: "COUNTERPARTY_INSUFFICIENT" });
    expect((await list(bob)).incoming[0].status).toBe("open");
  });

  it("offers expire", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    const bob = await player("bob", ["cat"]);
    const o = (await offer(alice, catForMugs)).json();
    clock = new Date(clock.getTime() + 73 * 3_600_000);
    expect((await list(bob)).incoming[0].status).toBe("expired");
    expect((await act(bob, o.id, "accept")).json()).toEqual({ error: "OFFER_NOT_OPEN" });
  });

  it("checks what you offer, who to, and how many are open", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    await player("bob", ["cat"]);
    expect((await offer(alice, { ...catForMugs, to: "alice" })).json().error).toBe("SELF_OFFER");
    expect((await offer(alice, { ...catForMugs, to: "ghost" })).json().error).toBe("PLAYER_NOT_FOUND");
    expect((await offer(alice, { ...catForMugs, give: { coins: 0, fighters: { mug: 3 } } })).json().error).toBe("INSUFFICIENT_UNITS");
    expect((await offer(alice, { ...catForMugs, give: { coins: 0, fighters: { unicorn: 1 } } })).json().error).toBe("UNKNOWN_FIGHTER");
    expect((await offer(alice, { ...catForMugs, give: { coins: 0, fighters: {} }, want: { coins: 0, fighters: {} } })).json().error).toBe("BAD_OFFER");
    expect((await offer(alice, { ...catForMugs, extra: 1 })).statusCode).toBe(400);
    for (let i = 0; i < 3; i++) expect((await offer(alice, catForMugs)).statusCode).toBe(201);
    expect((await offer(alice, catForMugs)).statusCode).toBe(429);
  });

  it("anyone signed in can see your binder, not your coins", async () => {
    const alice = await player("alice", ["mug", "mug", "cat"]);
    const bob = await player("bob");
    const r = await app.inject({ method: "GET", url: "/v1/players/alice", headers: bob });
    expect(r.statusCode).toBe(200);
    const p = r.json();
    expect(p).toMatchObject({ playerId: "alice", distinct: 2, units: 3, completeSets: [], arena: null });
    expect(p.binder).toEqual([{ id: "cat", count: 1 }, { id: "mug", count: 2 }]);
    expect(JSON.stringify(p)).not.toContain("coins");
    expect((await app.inject({ method: "GET", url: "/v1/players/ghost", headers: bob })).statusCode).toBe(404);
    expect((await app.inject({ method: "GET", url: "/v1/players/SYSTEM_FEES", headers: bob })).statusCode).toBe(404);
    expect((await app.inject({ method: "GET", url: "/v1/players/alice" })).statusCode).toBe(401);
    void alice;
  });

  it("the same idempotency key returns the same offer", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    await player("bob", ["cat"]);
    const a = await offer(alice, catForMugs, "same");
    const b = await offer(alice, catForMugs, "same");
    expect(b.headers["idempotent-replayed"]).toBe("true");
    expect(b.json().id).toBe(a.json().id);
    expect((await offer(alice, { ...catForMugs, note: "changed" }, "same")).statusCode).toBe(422);
  });

  it("survives a restart: accepted swaps replay from the log", async () => {
    const alice = await player("alice", ["mug", "mug"]);
    const bob = await player("bob", ["cat"]);
    const o = (await offer(alice, catForMugs)).json();
    await act(bob, o.id, "accept");
    await app.close();
    await start();
    expect(await owned(bob, "mug")).toBe(2);
    expect((await list(alice)).outgoing[0].status).toBe("accepted");
  });
});
