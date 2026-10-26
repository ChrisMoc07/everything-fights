import { PGlite } from "@electric-sql/pglite";
import fc from "fast-check";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { migrate, pgliteDb } from "../src/db/db.js";
import { RECON_VIEWS, persistEngine } from "../src/db/persist.js";
import { type Command, Engine } from "../src/engine/index.js";

const TABLES =
  "outbox, request_log, ledger_entries, issuance_events, trades, orders, inventory, markets, coin_balances, accounts";

let db: PGlite;

beforeAll(async () => {
  db = new PGlite();
  await migrate(pgliteDb(db));
});

afterAll(async () => {
  await db.close();
});

beforeEach(async () => {
  await db.exec(`TRUNCATE ${TABLES} CASCADE`);
});

async function reconViolations(): Promise<Record<string, unknown[]>> {
  const out: Record<string, unknown[]> = {};
  for (const v of RECON_VIEWS) {
    const r = await db.query(`SELECT * FROM ${v}`);
    if (r.rows.length) out[v] = r.rows;
  }
  return out;
}

async function rejects(sql: string, params: unknown[] = []): Promise<string> {
  try {
    await db.transaction(async (tx) => {
      await tx.query(sql, params);
    });
  } catch (err) {
    return (err as Error).message;
  }
  throw new Error(`expected failure: ${sql}`);
}

async function seedBasics() {
  await db.exec(`
    INSERT INTO accounts (id) VALUES ('alice'), ('bob');
    INSERT INTO markets (market, fighter_type, gameplay_version) VALUES ('cactus_v1', 'cactus', 1);
    INSERT INTO coin_balances (account_id, owned) VALUES ('alice', 100), ('bob', 100);
  `);
}

describe("schema constraints", () => {
  it("rejects reserved > owned (coins and units)", async () => {
    await seedBasics();
    expect(await rejects("UPDATE coin_balances SET reserved = 101 WHERE account_id = 'alice'")).toMatch(/check/i);
    await db.query("INSERT INTO inventory (account_id, market, owned) VALUES ('alice', 'cactus_v1', 2)");
    expect(await rejects("UPDATE inventory SET reserved = 3 WHERE account_id = 'alice'")).toMatch(/check/i);
  });

  it("rejects negative balances", async () => {
    await seedBasics();
    expect(await rejects("UPDATE coin_balances SET owned = -1 WHERE account_id = 'bob'")).toMatch(/check/i);
  });

  it("market name must equal type + version (v1 and v2 never share)", async () => {
    expect(
      await rejects("INSERT INTO markets (market, fighter_type, gameplay_version) VALUES ('cactus_v1', 'cactus', 2)"),
    ).toMatch(/check/i);
    expect(
      await rejects("INSERT INTO markets (market, fighter_type, gameplay_version) VALUES ('Cactus_v1', 'Cactus', 1)"),
    ).toMatch(/check/i);
  });

  it("players cannot take a SYSTEM_ name", async () => {
    expect(await rejects("INSERT INTO accounts (id, kind) VALUES ('SYSTEM_X', 'player')")).toMatch(/check/i);
  });

  it("order state must agree with quantities", async () => {
    await seedBasics();
    const insert = `INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key)
                    VALUES ('o1', 1, 'alice', 'cactus_v1', 'buy', 10, 5, $1, $2, 'k1')`;
    expect(await rejects(insert, [2, "filled"])).toMatch(/check/i);
    expect(await rejects(insert, [3, "open"])).toMatch(/check/i);
    expect(await rejects(insert, [5, "partially_filled"])).toMatch(/check/i);
    expect(await rejects(insert, [0, "canceled"])).toMatch(/check/i);
  });

  it("duplicate request key per account is rejected", async () => {
    await seedBasics();
    const insert = `INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key)
                    VALUES ($1, $2, 'alice', 'cactus_v1', 'buy', 10, 1, 1, 'open', 'same')`;
    await db.query(insert, ["o1", 1]);
    expect(await rejects(insert, ["o2", 2])).toMatch(/unique|duplicate/i);
  });

  it("the same reward can never be issued twice", async () => {
    await seedBasics();
    const insert = `INSERT INTO issuance_events (reward_ref, seq, account_id, kind, amount, reason)
                    VALUES ('claim-1', $1, 'alice', 'coins', 10, 'daily')`;
    await db.query(insert, [1]);
    expect(await rejects(insert, [2])).toMatch(/unique|duplicate/i);
  });

  it("self-trades are rejected", async () => {
    await seedBasics();
    await db.exec(`
      INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key) VALUES
        ('o1', 1, 'alice', 'cactus_v1', 'buy', 10, 1, 0, 'filled', 'k1'),
        ('o2', 2, 'alice', 'cactus_v1', 'sell', 10, 1, 0, 'filled', 'k2');
    `);
    expect(
      await rejects(`INSERT INTO trades (id, seq, market, buy_order_id, sell_order_id, buyer_id, seller_id, price, quantity, fee)
                     VALUES ('t1', 3, 'cactus_v1', 'o1', 'o2', 'alice', 'alice', 10, 1, 0)`),
    ).toMatch(/check/i);
  });

  it("an unbalanced trade ledger cannot commit (half a trade never lands)", async () => {
    await seedBasics();
    await db.exec(`
      INSERT INTO accounts (id, kind) VALUES ('SYSTEM_FEES', 'system');
      INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key) VALUES
        ('o1', 1, 'alice', 'cactus_v1', 'buy', 10, 1, 0, 'filled', 'k1'),
        ('o2', 2, 'bob', 'cactus_v1', 'sell', 10, 1, 0, 'filled', 'k2');
      INSERT INTO trades (id, seq, market, buy_order_id, sell_order_id, buyer_id, seller_id, price, quantity, fee)
        VALUES ('t1', 2, 'cactus_v1', 'o1', 'o2', 'alice', 'bob', 10, 1, 0);
    `);
    // buyer debited, seller never credited: simulates a crash mid-write
    const msg = await rejects(
      "INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id) VALUES (1, 2, 'alice', -10, 'trade_buyer', 't1')",
    );
    expect(msg).toMatch(/sums to -10/);
    const count = await db.query<{ n: number }>("SELECT count(*)::int AS n FROM ledger_entries");
    expect(count.rows[0]!.n).toBe(0);

    // the balanced version commits
    await db.transaction(async (tx) => {
      await tx.query(
        "INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id) VALUES (1, 2, 'alice', -10, 'trade_buyer', 't1')",
      );
      await tx.query(
        "INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id) VALUES (2, 2, 'bob', 10, 'trade_seller', 't1')",
      );
    });
  });
});

// ---------------------------------------------------------------- engine <-> database agreement

const ACCOUNTS = ["a", "b", "c"];
const MARKETS = ["cactus_v1", "guitar_v1", "cactus_v2"];

const stepArb = fc.oneof(
  fc.record({ k: fc.constant(0), acct: fc.nat(2), n: fc.integer({ min: 1, max: 300 }) }),
  fc.record({ k: fc.constant(1), acct: fc.nat(2), m: fc.nat(2), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant(2), acct: fc.nat(2), m: fc.nat(2), buy: fc.boolean(), p: fc.integer({ min: 1, max: 15 }), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant(2), acct: fc.nat(2), m: fc.nat(2), buy: fc.boolean(), p: fc.integer({ min: 1, max: 15 }), n: fc.integer({ min: 1, max: 5 }) }),
  fc.record({ k: fc.constant(3), pick: fc.nat(40) }),
  fc.record({ k: fc.constant(4), acct: fc.nat(2), other: fc.nat(2), m: fc.nat(2), n: fc.integer({ min: 0, max: 3 }), p: fc.integer({ min: 0, max: 150 }) }),
);

type DbStep = { k: number; acct?: number; other?: number; n?: number; m?: number; buy?: boolean; p?: number; pick?: number };

function buildEngine(steps: DbStep[], feeBps: number): Engine {
  const e = new Engine({ feeBps });
  steps.forEach((s, i) => {
    const rk = `r${i}`;
    let cmd: Command | null = null;
    if (s.k === 0 && "n" in s) cmd = { type: "issueCoins", accountId: ACCOUNTS[s.acct!]!, requestKey: rk, amount: s.n!, rewardRef: rk };
    else if (s.k === 1 && "m" in s)
      cmd = { type: "issueUnits", accountId: ACCOUNTS[s.acct!]!, requestKey: rk, market: MARKETS[s.m!]!, quantity: s.n!, rewardRef: rk };
    else if (s.k === 2 && "buy" in s)
      cmd = {
        type: "placeOrder",
        accountId: ACCOUNTS[s.acct!]!,
        requestKey: rk,
        market: MARKETS[s.m!]!,
        side: s.buy ? "buy" : "sell",
        limitPrice: s.p!,
        quantity: s.n!,
      };
    else if (s.k === 3 && "pick" in s) {
      const ids = [...e.orders.keys()];
      if (ids.length) {
        const o = e.orders.get(ids[s.pick! % ids.length]!)!;
        cmd = { type: "cancelOrder", accountId: o.accountId, requestKey: rk, orderId: o.id };
      }
    }
    else if (s.k === 4 && "other" in s)
      cmd = {
        type: "swap",
        accountId: ACCOUNTS[s.acct!]!,
        requestKey: rk,
        swapId: rk,
        counterpartyId: ACCOUNTS[s.other!]!,
        give: { coins: s.p!, units: {} },
        get: { coins: 0, units: s.n ? { [MARKETS[s.m!]!]: s.n } : {} },
      };
    if (cmd) e.execute(cmd);
  });
  return e;
}

describe("engine state fits the schema and reconciles", () => {
  it("random histories persist without constraint errors and every recon view is empty", async () => {
    await fc.assert(
      fc.asyncProperty(fc.array(stepArb, { minLength: 5, maxLength: 60 }), fc.integer({ min: 0, max: 400 }), async (steps, feeBps) => {
        await db.exec(`TRUNCATE ${TABLES} CASCADE`);
        const e = buildEngine(steps, feeBps);
        await db.transaction(async (tx) => persistEngine(e, tx));
        expect(await reconViolations()).toEqual({});
      }),
      { numRuns: 40 },
    );
  });

  it("reconciliation catches a corrupted reservation and a missing ledger entry", async () => {
    const e = new Engine();
    e.execute({ type: "issueCoins", accountId: "a", requestKey: "1", amount: 100, rewardRef: "1" });
    e.execute({ type: "issueUnits", accountId: "b", requestKey: "2", market: "cactus_v1", quantity: 3, rewardRef: "2" });
    e.execute({ type: "placeOrder", accountId: "b", requestKey: "3", market: "cactus_v1", side: "sell", limitPrice: 10, quantity: 3 });
    e.execute({ type: "placeOrder", accountId: "a", requestKey: "4", market: "cactus_v1", side: "buy", limitPrice: 12, quantity: 5 });
    await db.transaction(async (tx) => persistEngine(e, tx));
    expect(await reconViolations()).toEqual({});

    await db.exec("UPDATE coin_balances SET reserved = reserved + 1 WHERE account_id = 'a'");
    await db.exec("UPDATE coin_balances SET owned = owned + 5 WHERE account_id = 'b'"); // minted out of thin air
    const v = await reconViolations();
    expect(Object.keys(v).sort()).toEqual(["recon_coin_reservations", "recon_coin_supply", "recon_ledger_balances"]);
  });
});
