import { createHash, generateKeyPairSync, sign } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { buildApp } from "../src/http/app.js";
import { AppleVerifier, type Jwk } from "../src/service/apple.js";
import { Exchange } from "../src/service/exchange.js";

const BUNDLE = "com.christianmoczarny.everythingfights";
const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const jwk = { ...(publicKey.export({ format: "jwk" }) as Jwk), kid: "test-key", alg: "RS256", use: "sig" };
const other = generateKeyPairSync("rsa", { modulusLength: 2048 });

let clock = new Date("2026-10-25T12:00:00Z");
let fetches = 0;

function token(claims: Record<string, unknown>, opts: { kid?: string; key?: typeof privateKey } = {}) {
  const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = enc({ alg: "RS256", kid: opts.kid ?? "test-key" });
  const body = enc({ iss: "https://appleid.apple.com", aud: BUNDLE, exp: Math.floor(clock.getTime() / 1000) + 600, sub: "apple-001", ...claims });
  const sig = sign("RSA-SHA256", Buffer.from(`${head}.${body}`), opts.key ?? privateKey).toString("base64url");
  return `${head}.${body}.${sig}`;
}

let db: Db;
let app: FastifyInstance;

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
  fetches = 0;
  const apple = new AppleVerifier(BUNDLE, async () => {
    fetches++;
    return [jwk];
  }, () => clock);
  app = buildApp({ db, exchange: await Exchange.open(db), apple, devLogin: true, now: () => clock });
  await app.ready();
});

afterEach(async () => {
  await app.close();
  await db.close();
});

const signIn = (body: object) => app.inject({ method: "POST", url: "/v1/auth/apple", payload: body });

describe("Sign in with Apple", () => {
  it("first time asks for a name, then signs straight in", async () => {
    const t = token({});
    expect((await signIn({ identityToken: t })).json()).toEqual({ error: "NEEDS_PLAYER_ID" });
    const first = await signIn({ identityToken: t, playerId: "chris_m" });
    expect(first.statusCode).toBe(200);
    expect(first.json()).toMatchObject({ playerId: "chris_m", created: true });
    const me = await app.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${first.json().token}` } });
    expect(me.json().coins.owned).toBe(500);

    // later, no name needed; asking for another name changes nothing
    const again = await signIn({ identityToken: token({}), playerId: "someone_else" });
    expect(again.json()).toMatchObject({ playerId: "chris_m", created: false });
    const me2 = await app.inject({ method: "GET", url: "/v1/me", headers: { authorization: `Bearer ${again.json().token}` } });
    expect(me2.json().coins.owned, "starter coins only once").toBe(500);
    expect(fetches, "keys are cached").toBe(1);
  });

  it("names are first come first served, ignoring case", async () => {
    await signIn({ identityToken: token({ sub: "a" }), playerId: "Taken_Name" });
    expect((await signIn({ identityToken: token({ sub: "b" }), playerId: "taken_name" })).json()).toEqual({ error: "NAME_TAKEN" });
    expect((await app.inject({ method: "GET", url: "/v1/names/TAKEN_NAME" })).json().available).toBe(false);
    expect((await app.inject({ method: "GET", url: "/v1/names/free_one" })).json().available).toBe(true);
    expect((await app.inject({ method: "GET", url: "/v1/names/x" })).json()).toMatchObject({ available: false, reason: "INVALID_PLAYER_ID" });
    expect((await signIn({ identityToken: token({ sub: "c" }), playerId: "SYSTEM_FEES" })).statusCode).toBe(400);
  });

  it("refuses forged, foreign, expired and replayed tokens", async () => {
    const cases: [string, string][] = [
      [token({}, { key: other.privateKey }), "BAD_SIGNATURE"],
      [token({ iss: "https://evil.example" }), "WRONG_ISSUER"],
      [token({ aud: "com.someone.else" }), "WRONG_AUDIENCE"],
      [token({ exp: Math.floor(clock.getTime() / 1000) - 1 }), "EXPIRED"],
      [token({}, { kid: "unknown" }), "BAD_SIGNATURE"],
      ["aaaa.bbbb.cccc", "BAD_TOKEN"],
    ];
    for (const [t, code] of cases) {
      const r = await signIn({ identityToken: t, playerId: "anyone_1" });
      expect(r.statusCode, code).toBe(401);
      expect(r.json().error).toBe(code);
    }
    // a tampered body fails the signature
    const [h, , s] = token({}).split(".");
    const forged = `${h}.${Buffer.from(JSON.stringify({ iss: "https://appleid.apple.com", aud: BUNDLE, exp: 9e9, sub: "admin" })).toString("base64url")}.${s}`;
    expect((await signIn({ identityToken: forged, playerId: "anyone_2" })).json().error).toBe("BAD_SIGNATURE");
  });

  it("junk key ids don't make us hammer Apple for keys", async () => {
    await signIn({ identityToken: token({ sub: "warm" }), playerId: "warm_up" });
    const before = fetches;
    for (let i = 0; i < 20; i++) {
      const r = await signIn({ identityToken: token({}, { kid: `junk-${i}` }), playerId: "anyone_3" });
      expect(r.json().error).toBe("BAD_SIGNATURE");
    }
    expect(fetches - before).toBeLessThanOrEqual(1);
  });

  it("checks the nonce so a stolen token can't be replayed", async () => {
    const raw = "nonce-1234567890";
    const t = token({ nonce: createHash("sha256").update(raw).digest("hex") });
    expect((await signIn({ identityToken: t, nonce: "something-else", playerId: "n_player" })).json().error).toBe("BAD_NONCE");
    expect((await signIn({ identityToken: t, nonce: raw, playerId: "n_player" })).statusCode).toBe(200);
  });
});
