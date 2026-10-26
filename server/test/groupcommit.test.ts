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

const order = (who: string, key: string, side: "buy" | "sell", price: number): Command => ({
  type: "placeOrder", accountId: who, requestKey: key, market: "cactus_v1", side, limitPrice: price, quantity: 1,
});

async function seed(x: Exchange) {
  for (const p of ["a", "b", "c", "d"]) {
    await x.execute({ type: "issueCoins", accountId: p, requestKey: `c-${p}`, amount: 10_000, rewardRef: `c-${p}` });
    await x.execute({ type: "issueUnits", accountId: p, requestKey: `u-${p}`, market: "cactus_v1", quantity: 50, rewardRef: `u-${p}` });
  }
}

describe("group commit", () => {
  it("commands sent together share a transaction, and every one is saved exactly", async () => {
    const x = await Exchange.open(db);
    await seed(x);
    const before = x.batchSizes.length;
    // crossing orders from different players in one burst: trades happen inside the batch
    const cmds = Array.from({ length: 120 }, (_, i) => order("abcd"[i % 4]!, `o${i}`, i % 2 ? "buy" : "sell", 10 + (i % 5)));
    const results = await Promise.all(cmds.map((c) => x.execute(c)));
    expect(results.every((r) => r.ok)).toBe(true);
    const batches = x.batchSizes.slice(before);
    expect(batches.reduce((a, b) => a + b, 0)).toBe(120);
    expect(batches.length).toBeLessThan(10);
    expect(Math.max(...batches)).toBeGreaterThan(1);
    expect(x.state.trades.length).toBeGreaterThan(10);

    expect(checkInvariants(x.state)).toEqual([]);
    for (const v of RECON_VIEWS) expect((await db.query(`SELECT * FROM ${v}`)).rows, v).toEqual([]);
    const fromDisk = await Exchange.open(db);
    expect(snapshot(fromDisk.state)).toEqual(snapshot(x.state));
    const trades = await db.query<{ n: number }>("SELECT count(*)::int AS n FROM trades");
    expect(Number(trades.rows[0]!.n)).toBe(x.state.trades.length);
  });

  it("a failed write fails the whole batch, rolls memory back, and retries work", async () => {
    const x = await Exchange.open(db);
    await seed(x);
    const saved = snapshot(x.state);
    x.fault = (p) => {
      if (p === "afterTrades") throw new Error("disk full");
    };
    const cmds = Array.from({ length: 10 }, (_, i) => order("abcd"[i % 4]!, `f${i}`, i % 2 ? "buy" : "sell", 20));
    const settled = await Promise.allSettled(cmds.map((c) => x.execute(c)));
    expect(settled.every((s) => s.status === "rejected")).toBe(true);
    expect(snapshot(x.state)).toEqual(saved);

    x.fault = null;
    const again = await Promise.all(cmds.map((c) => x.execute(c)));
    expect(again.every((r) => r.ok && !r.replayed)).toBe(true);
    expect(snapshot((await Exchange.open(db)).state)).toEqual(snapshot(x.state));
  });

  it("prechecks see earlier commands in the same batch", async () => {
    const x = await Exchange.open(db);
    await seed(x);
    let seen = 0;
    const gate = () => (++seen > 2 ? "LIMIT" : null);
    const rs = await Promise.all([0, 1, 2, 3].map((i) => x.execute(order("a", `g${i}`, "sell", 99), gate)));
    expect(rs.map((r) => r.ok)).toEqual([true, true, false, false]);
  });
});
