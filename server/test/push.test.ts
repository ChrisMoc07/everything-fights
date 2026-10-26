import { generateKeyPairSync, verify } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { type Catalog, loadCatalog } from "../src/catalog.js";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { apnsJwt, apnsPayload, type PushMessage, type PushResult, type Pusher } from "../src/push/apns.js";
import { Notifier } from "../src/push/notifier.js";
import { Arena, type ArenaConfig } from "../src/service/arena.js";
import { ClaimLedger } from "../src/service/claims.js";
import { Exchange } from "../src/service/exchange.js";
import { Offers } from "../src/service/offers.js";

const catalog = loadCatalog() as Catalog & { arena: ArenaConfig };

class FakePusher implements Pusher {
  sent: PushMessage[] = [];
  answer: (m: PushMessage) => PushResult = () => ({ ok: true });
  async send(m: PushMessage) {
    this.sent.push(m);
    return this.answer(m);
  }
}

let db: Db;
let app: FastifyInstance;
let pusher: FakePusher;
let notifier: Notifier;
const TOKEN_A = "a".repeat(64);
const TOKEN_B = "b".repeat(64);

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  pusher = new FakePusher();
  notifier = new Notifier(db, pusher);
  const exchange = await Exchange.open(db);
  const claims = new ClaimLedger(1000);
  await claims.load(db);
  let seed = 5n;
  const arena = new Arena(db, catalog, (p, m) => exchange.state.holding(p, m).owned, () => new Date(), () => (seed += 7919n));
  arena.onFight = (f) => notifier.notify(f.opponent, "defended", `${f.attacker} attacked`, f.result, { battleId: f.battleId });
  const offers = new Offers(db, exchange, catalog, undefined, {}, { notifier });
  app = buildApp({ db, exchange, devLogin: true, catalog, claims, arena, offers, notifier });
  await app.ready();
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
    await app.inject({ method: "POST", url: "/v1/claims/scan", headers: auth, payload: { fighterType: f, claimId: `claim-${id}-${n++}` } });
  }
  return auth;
}
const register = (a: Auth, token: string, sandbox = false) =>
  app.inject({ method: "PUT", url: "/v1/devices", headers: a, payload: { token, sandbox } });

describe("APNs format", () => {
  it("signs a token Apple can check with our public key", () => {
    const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
    const jwt = apnsJwt({ keyId: "KEY123", teamId: "TEAM456" }, privateKey, 1_800_000_000);
    const [h, c, s] = jwt.split(".");
    expect(JSON.parse(Buffer.from(h!, "base64url").toString())).toEqual({ alg: "ES256", kid: "KEY123" });
    expect(JSON.parse(Buffer.from(c!, "base64url").toString())).toEqual({ iss: "TEAM456", iat: 1_800_000_000 });
    const sig = Buffer.from(s!, "base64url");
    expect(sig.length).toBe(64);
    expect(verify("sha256", Buffer.from(`${h}.${c}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, sig)).toBe(true);
  });

  it("puts the alert under aps and our data next to it", () => {
    const p = JSON.parse(apnsPayload({ token: "t", sandbox: false, title: "Hi", body: "There", data: { offerId: 3 }, badge: 2 }));
    expect(p).toEqual({ aps: { alert: { title: "Hi", body: "There" }, sound: "default", badge: 2 }, offerId: 3 });
  });
});

describe("notifications", () => {
  it("an offer pings the receiver, accepting pings the sender", async () => {
    const alice = await player("alice", ["mug"]);
    const bob = await player("bob", ["cat"]);
    expect((await register(bob, TOKEN_B, true)).statusCode).toBe(204);
    expect((await register(alice, TOKEN_A)).statusCode).toBe(204);
    const o = await app.inject({
      method: "POST", url: "/v1/offers", headers: { ...alice, "idempotency-key": "o1" },
      payload: { to: "bob", give: { coins: 0, fighters: { mug: 1 } }, want: { coins: 0, fighters: { cat: 1 } } },
    });
    await notifier.flush();
    expect(pusher.sent).toHaveLength(1);
    expect(pusher.sent[0]).toMatchObject({ token: TOKEN_B, sandbox: true, title: "alice sent you an offer", body: "mug for cat" });
    expect(pusher.sent[0]!.data).toMatchObject({ kind: "offer", offerId: o.json().id });

    await app.inject({ method: "POST", url: `/v1/offers/${o.json().id}/accept`, headers: bob });
    await notifier.flush();
    expect(pusher.sent.at(-1)).toMatchObject({ token: TOKEN_A, title: "bob took your offer" });
  });

  it("a defender hears about attacks, but not about replays", async () => {
    const team = ["mug", "spoon", "kettle"];
    const a = await player("att", team);
    const d = await player("def", team);
    await register(d, TOKEN_B);
    await app.inject({ method: "PUT", url: "/v1/arena/defense", headers: d, payload: { team } });
    const fight = () => app.inject({ method: "POST", url: "/v1/arena/fights", headers: { ...a, "idempotency-key": "f1" }, payload: { opponent: "def", team } });
    await fight();
    await fight();
    await notifier.flush();
    expect(pusher.sent.filter((m) => m.token === TOKEN_B)).toHaveLength(1);
    expect(pusher.sent[0]!.title).toBe("att attacked");
  });

  it("forgets dead tokens and retries failures, never double-sends", async () => {
    await player("carol");
    await notifier.registerDevice("carol", TOKEN_A, false);
    await notifier.registerDevice("carol", TOKEN_B, false);
    pusher.answer = (m) => (m.token === TOKEN_A ? { ok: false, gone: true, reason: "Unregistered" } : { ok: false, gone: false, reason: "TooManyRequests" });
    await notifier.notify("carol", "season", "Season over", "Collect your coins");
    await notifier.flush();
    const tokens = await db.query<{ token: string }>("SELECT token FROM device_tokens WHERE player_id = 'carol'");
    expect(tokens.rows.map((r) => r.token)).toEqual([TOKEN_B]);

    pusher.answer = () => ({ ok: true });
    pusher.sent = [];
    await notifier.flush();
    expect(pusher.sent).toHaveLength(1);
    await notifier.flush();
    expect(pusher.sent).toHaveLength(1);
  });

  it("checks device tokens", async () => {
    const a = await player("alice");
    expect((await register(a, "not-hex")).statusCode).toBe(400);
    expect((await app.inject({ method: "PUT", url: "/v1/devices", payload: { token: TOKEN_A } })).statusCode).toBe(401);
    await register(a, TOKEN_A.toUpperCase());
    expect((await app.inject({ method: "DELETE", url: `/v1/devices/${TOKEN_A}`, headers: a })).statusCode).toBe(204);
    const left = await db.query("SELECT 1 FROM device_tokens");
    expect(left.rows).toEqual([]);
  });
});
