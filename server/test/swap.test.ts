import { describe, expect, it } from "vitest";
import { Engine, checkInvariants, type Swap } from "../src/engine/index.js";
import { TestExchange, key } from "./helpers.js";

const MUG = "mug_v1";
const CAT = "cat_v1";

function swap(x: TestExchange, over: Partial<Swap> = {}) {
  const cmd: Swap = {
    type: "swap",
    accountId: "bob",
    requestKey: key(),
    swapId: key(),
    counterpartyId: "alice",
    give: { coins: 0, units: { [CAT]: 1 } },
    get: { coins: 50, units: { [MUG]: 2 } },
    ...over,
  };
  const r = x.e.execute(cmd);
  expect(checkInvariants(x.e)).toEqual([]);
  return r;
}

function setup() {
  const x = new TestExchange();
  x.coins("alice", 500);
  x.units("alice", MUG, 3);
  x.coins("bob", 100);
  x.units("bob", CAT, 1);
  return x;
}

describe("swap", () => {
  it("moves both sides at once and keeps the ledger balanced", () => {
    const x = setup();
    expect(swap(x).ok).toBe(true);
    expect(x.coinsOf("alice").owned).toBe(450);
    expect(x.coinsOf("bob").owned).toBe(150);
    expect(x.unitsOf("alice", MUG).owned).toBe(1);
    expect(x.unitsOf("alice", CAT).owned).toBe(1);
    expect(x.unitsOf("bob", MUG).owned).toBe(2);
    expect(x.unitsOf("bob", CAT).owned).toBe(0);
    const rows = x.e.ledger.filter((l) => l.reason === "swap");
    expect(rows.map((l) => l.delta).sort()).toEqual([-50, 50]);
    expect(x.e.events.at(-1)?.type).toBe("SwapSettled");
  });

  it("refuses when either side is short, and changes nothing", () => {
    const x = setup();
    const before = JSON.stringify([x.coinsOf("alice"), x.coinsOf("bob")]);
    expect(swap(x, { give: { coins: 0, units: { [CAT]: 2 } } })).toEqual({ ok: false, code: "INSUFFICIENT_UNITS" });
    expect(swap(x, { give: { coins: 101, units: {} } })).toEqual({ ok: false, code: "INSUFFICIENT_COINS" });
    expect(swap(x, { get: { coins: 501, units: {} } })).toEqual({ ok: false, code: "COUNTERPARTY_INSUFFICIENT" });
    expect(JSON.stringify([x.coinsOf("alice"), x.coinsOf("bob")])).toBe(before);
  });

  it("can't spend units locked in a sell order", () => {
    const x = setup();
    x.sell("alice", MUG, 10, 2);
    expect(swap(x).ok).toBe(false);
    expect(swap(x, { get: { coins: 0, units: { [MUG]: 1 } } }).ok).toBe(true);
  });

  it("settles a swap id once, and a retry is a replay", () => {
    const x = setup();
    const k = key();
    expect(swap(x, { requestKey: k, swapId: "s1" }).ok).toBe(true);
    expect(swap(x, { requestKey: k, swapId: "s1" })).toMatchObject({ ok: true, replayed: true });
    expect(swap(x, { swapId: "s1" })).toEqual({ ok: false, code: "DUPLICATE_SWAP" });
    expect(x.unitsOf("bob", MUG).owned).toBe(2);
  });

  it("rejects malformed swaps", () => {
    const x = setup();
    const bad: Partial<Swap>[] = [
      { counterpartyId: "bob" },
      { counterpartyId: "SYSTEM_FEES" },
      { give: { coins: -1, units: {} } },
      { give: { coins: 0, units: { "not a market": 1 } } },
      { give: { coins: 0, units: { [CAT]: 0 } } },
      { give: { coins: 0, units: {} }, get: { coins: 0, units: {} } },
    ];
    for (const b of bad) expect(swap(x, b)).toEqual({ ok: false, code: "INVALID_SWAP" });
    expect(swap(x, { counterpartyId: "nobody" })).toEqual({ ok: false, code: "ACCOUNT_NOT_FOUND" });
  });

  it("replays to the same state", () => {
    const x = setup();
    swap(x);
    const y = new Engine();
    for (const c of x.e.commandLog) y.execute(c);
    expect(y.coins("bob")).toEqual(x.e.coins("bob"));
    expect(y.hasSwap(x.e.commandLog.at(-1)!.type === "swap" ? (x.e.commandLog.at(-1) as Swap).swapId : "")).toBe(true);
  });
});
