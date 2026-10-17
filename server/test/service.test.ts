import fc from "fast-check";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { type Db, migrate, openDb } from "../src/db/db.js";
import { RECON_VIEWS } from "../src/db/persist.js";
import { type Command, checkInvariants, snapshot } from "../src/engine/index.js";
import { Exchange } from "../src/service/exchange.js";

let db: Db;

beforeEach(async () => {
  db = await openDb("pglite:memory");
  await migrate(db);
});

afterEach(async () => {
  await db.close();
});

/** Asserts the database projections equal the engine's in-memory state, and reconcile. */
async function expectDbMatches(x: Exchange) {
  const e = x.state;
  expect(checkInvariants(e)).toEqual([]);

  for (const v of RECON_VIEWS) {
    const { rows } = await db.query(`SELECT * FROM ${v}`);
    expect(rows, v).toEqual([]);
  }

  const coins = new Map(
    (await db.query<{ account_id: string; owned: number; reserved: number }>(
      "SELECT account_id, owned::int AS owned, reserved::int AS reserved FROM coin_balances",
    )).rows.map((r) => [r.account_id, { owned: r.owned, reserved: r.reserved }]),
  );
  for (const a of e.accounts.values()) {
    expect(coins.get(a.id) ?? { owned: 0, reserved: 0 }, `coins ${a.id}`).toEqual(a.coins);
  }

  const inv = new Map(
    (await db.query<{ k: string; owned: number; reserved: number }>(
      "SELECT account_id || '/' || market AS k, owned, reserved FROM inventory",
    )).rows.map((r) => [r.k, { owned: r.owned, reserved: r.reserved }]),
  );
  for (const a of e.accounts.values()) {
    for (const [m, h] of a.units) {
      expect(inv.get(`${a.id}/${m}`) ?? { owned: 0, reserved: 0 }, `units ${a.id}/${m}`).toEqual(h);
    }
  }

  const orders = (
    await db.query<{ id: string; remaining_qty: number; state: string }>(
      "SELECT id, remaining_qty, state FROM orders ORDER BY seq",
    )
  ).rows;
  expect(orders).toEqual([...e.orders.values()].map((o) => ({ id: o.id, remaining_qty: o.remainingQty, state: o.state })));

  const count = async (t: string) => Number((await db.query<{ n: number }>(`SELECT count(*)::int AS n FROM ${t}`)).rows[0]!.n);
  expect(await count("trades")).toBe(e.trades.length);
  expect(await count("ledger_entries")).toBe(e.ledger.length);
  expect(await count("outbox")).toBe(e.events.length);
  expect(await count("command_log")).toBe(e.commandLog.length);
}

const ACCTS = ["ann", "ben", "cat"];
const MKTS = ["cactus_v1", "guitar_v1"];
const stepArb = fc.oneof(
  fc.record({ k: fc.constant("coins" as const), a: fc.nat(2), n: fc.integer({ min: 1, max: 300 }) }),
  fc.record({ k: fc.constant("units" as const), a: fc.nat(2), m: fc.nat(1), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant("order" as const), a: fc.nat(2), m: fc.nat(1), buy: fc.boolean(), p: fc.integer({ min: 1, max: 15 }), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant("order" as const), a: fc.nat(2), m: fc.nat(1), buy: fc.boolean(), p: fc.integer({ min: 1, max: 15 }), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant("cancel" as const), a: fc.nat(2), pick: fc.nat(30) }),
);

function toCmd(x: Exchange, s: fc.Arbitrary<unknown> extends never ? never : any, i: number): Command | null {
  const rk = `r${i}`;
  const a = ACCTS[s.a]!;
  if (s.k === "coins") return { type: "issueCoins", accountId: a, requestKey: rk, amount: s.n, rewardRef: rk };
  if (s.k === "units") return { type: "issueUnits", accountId: a, requestKey: rk, market: MKTS[s.m]!, quantity: s.n, rewardRef: rk };
  if (s.k === "order")
    return { type: "placeOrder", accountId: a, requestKey: rk, market: MKTS[s.m]!, side: s.buy ? "buy" : "sell", limitPrice: s.p, quantity: s.n };
  const ids = [...x.state.orders.keys()];
  if (!ids.length) return null;
  return { type: "cancelOrder", accountId: a, requestKey: rk, orderId: ids[s.pick % ids.length]! };
}

describe("every command is persisted atomically", () => {
  it("random histories: database equals memory after every command, and a restart rebuilds it exactly", async () => {
    await fc.assert(
      fc.asyncProperty(fc.array(stepArb, { minLength: 1, maxLength: 40 }), async (steps) => {
        await db.exec(
          "TRUNCATE outbox, request_log, command_log, ledger_entries, issuance_events, trades, orders, inventory, markets, coin_balances, sessions, accounts CASCADE; UPDATE sequencer SET last_command_id = 0, next_event_id = 1",
        );
        const x = await Exchange.open(db, { feeBps: 100 });
        for (let i = 0; i < steps.length; i++) {
          const cmd = toCmd(x, steps[i], i);
          if (cmd) await x.execute(cmd);
        }
        await expectDbMatches(x);
        const restarted = await Exchange.open(db, { feeBps: 100 });
        expect(snapshot(restarted.state)).toEqual(snapshot(x.state));
      }),
      { numRuns: 30 },
    );
  }, 180_000);
});

describe("crash during a commit", () => {
  const points = ["afterCommandLog", "afterBalances", "afterTrades", "beforeCommit"] as const;

  for (const point of points) {
    it(`failure at ${point}: nothing is saved, memory rolls back, and the retry succeeds`, async () => {
      const x = await Exchange.open(db);
      await x.execute({ type: "issueUnits", accountId: "sel", requestKey: "1", market: "cactus_v1", quantity: 3, rewardRef: "u1" });
      await x.execute({ type: "issueCoins", accountId: "buy", requestKey: "2", amount: 500, rewardRef: "c1" });
      await x.execute({ type: "placeOrder", accountId: "sel", requestKey: "3", market: "cactus_v1", side: "sell", limitPrice: 40, quantity: 3 });
      const before = snapshot(x.state);

      const trade: Command = { type: "placeOrder", accountId: "buy", requestKey: "4", market: "cactus_v1", side: "buy", limitPrice: 45, quantity: 2 };
      x.fault = (p) => {
        if (p === point) throw new Error(`simulated crash at ${p}`);
      };
      await expect(x.execute(trade)).rejects.toThrow("simulated crash");
      x.fault = null;

      // half a trade never lands: memory is back to the committed state, db agrees
      expect(snapshot(x.state)).toEqual(before);
      await expectDbMatches(x);

      // the client's retry (same request key) goes through cleanly
      const r = await x.execute(trade);
      expect(r).toMatchObject({ ok: true, filledQty: 2 });
      expect(r.replayed).toBeUndefined();
      await expectDbMatches(x);
    });
  }
});

describe("lost response, then retry after a server restart", () => {
  it("returns the recorded result and changes nothing", async () => {
    const x = await Exchange.open(db);
    await x.execute({ type: "issueCoins", accountId: "buy", requestKey: "1", amount: 500, rewardRef: "c1" });
    const cmd: Command = { type: "placeOrder", accountId: "buy", requestKey: "order-1", market: "cactus_v1", side: "buy", limitPrice: 10, quantity: 2 };
    const first = await x.execute(cmd);

    const restarted = await Exchange.open(db);
    const again = await restarted.execute(cmd);
    expect(again).toEqual({ ...first, replayed: true });
    expect(restarted.state.orders.size).toBe(1);
    await expectDbMatches(restarted);
  });
});

describe("concurrent requests are serialized", () => {
  it("two buyers race for the last unit: exactly one gets it", async () => {
    const x = await Exchange.open(db);
    await x.execute({ type: "issueUnits", accountId: "sel", requestKey: "1", market: "cactus_v1", quantity: 1, rewardRef: "u" });
    await x.execute({ type: "issueCoins", accountId: "b1", requestKey: "2", amount: 100, rewardRef: "c1" });
    await x.execute({ type: "issueCoins", accountId: "b2", requestKey: "3", amount: 100, rewardRef: "c2" });
    await x.execute({ type: "placeOrder", accountId: "sel", requestKey: "4", market: "cactus_v1", side: "sell", limitPrice: 40, quantity: 1 });

    const [r1, r2] = await Promise.all([
      x.execute({ type: "placeOrder", accountId: "b1", requestKey: "x", market: "cactus_v1", side: "buy", limitPrice: 40, quantity: 1 }),
      x.execute({ type: "placeOrder", accountId: "b2", requestKey: "y", market: "cactus_v1", side: "buy", limitPrice: 40, quantity: 1 }),
    ]);
    const filled = [r1, r2].filter((r) => r.ok && r.filledQty === 1);
    expect(filled).toHaveLength(1);
    expect(x.state.holding("b1", "cactus_v1").owned + x.state.holding("b2", "cactus_v1").owned).toBe(1);
    await expectDbMatches(x);
  });

  it("a hundred parallel commands all land in order", async () => {
    const x = await Exchange.open(db);
    await x.execute({ type: "issueCoins", accountId: "p", requestKey: "seed", amount: 1_000_000, rewardRef: "seed" });
    await Promise.all(
      Array.from({ length: 100 }, (_, i) =>
        x.execute({ type: "placeOrder", accountId: "p", requestKey: `o${i}`, market: "cactus_v1", side: "buy", limitPrice: 1 + (i % 7), quantity: 1 }),
      ),
    );
    expect(x.state.orders.size).toBe(100);
    await expectDbMatches(x);
  });
});
