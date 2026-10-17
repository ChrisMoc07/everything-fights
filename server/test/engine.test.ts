import { describe, expect, it } from "vitest";
import { Engine, checkInvariants, snapshot } from "../src/engine/index.js";
import { TestExchange, key, orderId } from "./helpers.js";

const CACTUS = "cactus_v1";

describe("worked example from the plan", () => {
  it("3 cactus at 40 vs buy 2 up to 45 -> 2 trade at 40, seller keeps 1 open", () => {
    const x = new TestExchange();
    x.units("seller", CACTUS, 3);
    x.coins("buyer", 1000);

    const sell = x.sell("seller", CACTUS, 40, 3);
    const buy = x.buy("buyer", CACTUS, 45, 2);

    expect(buy).toMatchObject({ ok: true, orderState: "filled", filledQty: 2, remainingQty: 0 });
    expect(x.e.trades).toHaveLength(1);
    expect(x.e.trades[0]).toMatchObject({ price: 40, quantity: 2 });

    // buyer paid 80, not 90; nothing left reserved
    expect(x.coinsOf("buyer")).toEqual({ owned: 920, reserved: 0 });
    expect(x.unitsOf("buyer", CACTUS)).toEqual({ owned: 2, reserved: 0 });

    // seller got 80, still has 1 unit reserved on an open order
    expect(x.coinsOf("seller")).toEqual({ owned: 80, reserved: 0 });
    expect(x.unitsOf("seller", CACTUS)).toEqual({ owned: 1, reserved: 1 });
    expect(x.e.orders.get(orderId(sell))).toMatchObject({ state: "partially_filled", remainingQty: 1 });
  });
});

describe("price-time priority", () => {
  it("fills best price first, then earliest at the same price", () => {
    const x = new TestExchange();
    for (const s of ["s1", "s2", "s3"]) x.units(s, CACTUS, 1);
    x.coins("b", 1000);

    const a = x.sell("s1", CACTUS, 50, 1); // worse price
    const b = x.sell("s2", CACTUS, 40, 1); // best price, earlier
    const c = x.sell("s3", CACTUS, 40, 1); // best price, later

    x.buy("b", CACTUS, 50, 2);
    expect(x.e.trades.map((t) => t.sellOrderId)).toEqual([orderId(b), orderId(c)]);
    expect(x.e.orders.get(orderId(a))!.state).toBe("open");
  });

  it("an incoming sell executes at the resting bid price", () => {
    const x = new TestExchange();
    x.coins("b", 1000);
    x.units("s", CACTUS, 1);
    x.buy("b", CACTUS, 60, 1);
    x.sell("s", CACTUS, 30, 1);
    expect(x.e.trades[0]!.price).toBe(60);
    expect(x.coinsOf("s").owned).toBe(60);
  });

  it("walks several price levels and rests the remainder", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 5);
    x.coins("b", 10_000);
    x.sell("s", CACTUS, 10, 1);
    x.sell("s", CACTUS, 20, 1);
    x.sell("s", CACTUS, 30, 1);
    const r = x.buy("b", CACTUS, 25, 4);
    expect(r).toMatchObject({ ok: true, filledQty: 2, remainingQty: 2, orderState: "partially_filled" });
    // paid 10 + 20 = 30; still reserves 25 * 2 = 50 for the resting remainder
    expect(x.coinsOf("b")).toEqual({ owned: 9970, reserved: 50 });
    expect(x.e.book(CACTUS).bestBid()!.limitPrice).toBe(25);
    expect(x.e.book(CACTUS).bestAsk()!.limitPrice).toBe(30);
  });
});

describe("failure test: two buyers compete for the last unit", () => {
  it("exactly one gets it; the other keeps its funds (reserved on an open order)", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 1);
    x.coins("b1", 100);
    x.coins("b2", 100);
    x.sell("s", CACTUS, 40, 1);

    const r1 = x.buy("b1", CACTUS, 40, 1);
    const r2 = x.buy("b2", CACTUS, 40, 1);

    expect(r1).toMatchObject({ orderState: "filled" });
    expect(r2).toMatchObject({ orderState: "open", filledQty: 0 });
    expect(x.unitsOf("b1", CACTUS).owned).toBe(1);
    expect(x.unitsOf("b2", CACTUS).owned).toBe(0);
    expect(x.coinsOf("b2")).toEqual({ owned: 100, reserved: 40 });

    x.cancel("b2", orderId(r2));
    expect(x.coinsOf("b2")).toEqual({ owned: 100, reserved: 0 });
  });
});

describe("failure test: retry after a lost response", () => {
  it("same request key + same content returns the recorded result and changes nothing", () => {
    const x = new TestExchange();
    x.coins("b", 1000);
    const before = snapshot(x.e);

    const first = x.buy("b", CACTUS, 40, 2, "retry-1");
    const afterFirst = snapshot(x.e);
    const second = x.buy("b", CACTUS, 40, 2, "retry-1");

    expect(second).toEqual({ ...first, replayed: true });
    expect(snapshot(x.e)).toEqual(afterFirst);
    expect(afterFirst).not.toEqual(before);
    expect([...x.e.orders.values()]).toHaveLength(1);
  });

  it("issuance retries never mint twice", () => {
    const e = new Engine();
    const cmd = { type: "issueCoins", accountId: "p", requestKey: "claim-7", amount: 50, rewardRef: "daily-2026-10-16-p" } as const;
    e.execute(cmd);
    e.execute(cmd);
    e.execute(cmd);
    expect(e.coins("p").owned).toBe(50);
    expect(e.issued.coins).toBe(50);
  });

  it("a different request with the same reward ref is rejected", () => {
    const e = new Engine();
    e.execute({ type: "issueCoins", accountId: "p", requestKey: "a", amount: 50, rewardRef: "claim-1" });
    const r = e.execute({ type: "issueCoins", accountId: "p", requestKey: "b", amount: 50, rewardRef: "claim-1" });
    expect(r).toEqual({ ok: false, code: "DUPLICATE_REWARD" });
    expect(e.coins("p").owned).toBe(50);
  });

  it("reusing a request key with different content is rejected", () => {
    const x = new TestExchange();
    x.coins("b", 1000);
    x.buy("b", CACTUS, 40, 2, "same-key");
    const r = x.buy("b", CACTUS, 41, 2, "same-key");
    expect(r).toEqual({ ok: false, code: "REQUEST_KEY_REUSED" });
  });

  it("request keys are scoped per account", () => {
    const x = new TestExchange();
    x.coins("a", 100);
    x.coins("b", 100);
    expect(x.buy("a", CACTUS, 10, 1, "k")).toMatchObject({ ok: true });
    expect(x.buy("b", CACTUS, 10, 1, "k")).toMatchObject({ ok: true });
  });

  it("a retried rejection stays rejected even if it would now succeed", () => {
    const x = new TestExchange();
    x.coins("b", 10);
    const r1 = x.buy("b", CACTUS, 40, 1, "k-poor");
    x.coins("b", 1000);
    const r2 = x.buy("b", CACTUS, 40, 1, "k-poor");
    expect(r1).toEqual({ ok: false, code: "INSUFFICIENT_COINS" });
    expect(r2).toEqual({ ok: false, code: "INSUFFICIENT_COINS", replayed: true });
  });
});

describe("failure test: crash before or after commit", () => {
  it("replaying the command log rebuilds identical state (never a partial trade)", () => {
    const x = new TestExchange({ feeBps: 250 });
    x.units("s", CACTUS, 5);
    x.coins("b", 1000);
    x.sell("s", CACTUS, 40, 3);
    const open = x.buy("b", CACTUS, 45, 5);
    x.cancel("b", orderId(open));
    x.sell("s", CACTUS, 39, 2);

    // "Crash after commit": rebuild from the durable log.
    const rebuilt = new Engine({ feeBps: 250 });
    for (const cmd of x.e.commandLog) rebuilt.execute(cmd);
    expect(snapshot(rebuilt)).toEqual(snapshot(x.e));
    expect(checkInvariants(rebuilt)).toEqual([]);

    // "Crash before commit": the last command never made it into the log.
    const truncated = new Engine({ feeBps: 250 });
    for (const cmd of x.e.commandLog.slice(0, -1)) truncated.execute(cmd);
    expect(checkInvariants(truncated)).toEqual([]);
    expect(truncated.trades.length).toBeLessThanOrEqual(x.e.trades.length);
  });
});

describe("failure test: cancel racing a fill", () => {
  it("cancel after a partial fill releases only the unfilled remainder", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 2);
    x.coins("b", 1000);
    const buy = x.buy("b", CACTUS, 50, 5); // reserves 250
    x.sell("s", CACTUS, 45, 2); // fills 2 at 50 (resting price)

    expect(x.coinsOf("b")).toEqual({ owned: 900, reserved: 150 });
    const c = x.cancel("b", orderId(buy));
    expect(c).toMatchObject({ ok: true, releasedQty: 3, orderState: "canceled" });
    expect(x.coinsOf("b")).toEqual({ owned: 900, reserved: 0 });
    expect(x.unitsOf("b", CACTUS).owned).toBe(2);
  });

  it("a cancel that loses the race to a full fill is rejected and returns nothing", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 1);
    x.coins("b", 1000);
    const sell = x.sell("s", CACTUS, 40, 1);
    x.buy("b", CACTUS, 40, 1); // sequencer applies the fill first
    const c = x.cancel("s", orderId(sell));
    expect(c).toEqual({ ok: false, code: "ORDER_NOT_OPEN" });
    expect(x.unitsOf("s", CACTUS)).toEqual({ owned: 0, reserved: 0 });
  });

  it("cancelling twice releases once", () => {
    const x = new TestExchange();
    x.coins("b", 100);
    const buy = x.buy("b", CACTUS, 10, 5);
    x.cancel("b", orderId(buy));
    expect(x.cancel("b", orderId(buy))).toEqual({ ok: false, code: "ORDER_NOT_OPEN" });
    expect(x.coinsOf("b")).toEqual({ owned: 100, reserved: 0 });
  });

  it("expiry behaves like cancel but ends in expired", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 3);
    const sell = x.sell("s", CACTUS, 40, 3);
    expect(x.expire("s", orderId(sell))).toMatchObject({ ok: true, orderState: "expired", releasedQty: 3 });
    expect(x.unitsOf("s", CACTUS)).toEqual({ owned: 3, reserved: 0 });
  });
});

describe("failure test: forged or invalid requests are rejected", () => {
  const cases: Array<[string, (x: TestExchange) => unknown, string]> = [
    ["sell units you do not own", (x) => x.sell("b", CACTUS, 10, 1), "INSUFFICIENT_UNITS"],
    ["sell more than you own", (x) => x.sell("s", CACTUS, 10, 4), "INSUFFICIENT_UNITS"],
    ["buy beyond your coins", (x) => x.buy("b", CACTUS, 101, 1), "INSUFFICIENT_COINS"],
    ["zero price", (x) => x.buy("b", CACTUS, 0, 1), "INVALID_PRICE"],
    ["negative price", (x) => x.buy("b", CACTUS, -5, 1), "INVALID_PRICE"],
    ["fractional price", (x) => x.buy("b", CACTUS, 10.5, 1), "INVALID_PRICE"],
    ["price above max", (x) => x.buy("b", CACTUS, 1_000_001, 1), "INVALID_PRICE"],
    ["zero quantity", (x) => x.buy("b", CACTUS, 10, 0), "INVALID_QUANTITY"],
    ["excessive quantity", (x) => x.buy("b", CACTUS, 1, 10_001), "INVALID_QUANTITY"],
    ["fractional quantity", (x) => x.buy("b", CACTUS, 1, 1.5), "INVALID_QUANTITY"],
    ["market without version", (x) => x.buy("b", "cactus", 10, 1), "INVALID_MARKET"],
    ["unknown account", (x) => x.buy("ghost", CACTUS, 10, 1), "ACCOUNT_NOT_FOUND"],
    ["acting as a system account", (x) => x.buy("SYSTEM_FEES", CACTUS, 1, 1), "INVALID_ACCOUNT"],
  ];

  for (const [name, act, code] of cases) {
    it(name, () => {
      const x = new TestExchange();
      x.coins("b", 100);
      x.units("s", CACTUS, 3);
      const before = snapshot(x.e);
      expect(act(x)).toMatchObject({ ok: false, code });
      // rejection changes nothing except the request log
      expect(snapshot(x.e)).toEqual(before);
    });
  }

  it("cannot cancel another user's order (looks not found)", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 1);
    x.coins("b", 100);
    const sell = x.sell("s", CACTUS, 40, 1);
    expect(x.cancel("b", orderId(sell))).toEqual({ ok: false, code: "ORDER_NOT_FOUND" });
    expect(x.e.orders.get(orderId(sell))!.state).toBe("open");
  });

  it("reserved assets cannot be listed or spent twice", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 2);
    x.coins("b", 100);
    x.sell("s", CACTUS, 40, 2);
    expect(x.sell("s", CACTUS, 30, 1)).toMatchObject({ ok: false, code: "INSUFFICIENT_UNITS" });
    x.buy("b", CACTUS, 30, 3); // reserves 90 (does not cross the 40 ask)
    expect(x.buy("b", CACTUS, 11, 1)).toMatchObject({ ok: false, code: "INSUFFICIENT_COINS" });
  });
});

describe("self-trade prevention", () => {
  it("rejects an order that would cross the same account's resting order", () => {
    const x = new TestExchange();
    x.units("p", CACTUS, 2);
    x.coins("p", 1000);
    x.sell("p", CACTUS, 40, 1);
    expect(x.buy("p", CACTUS, 45, 1)).toMatchObject({ ok: false, code: "SELF_TRADE" });
    // non-crossing quotes on both sides are fine (market making)
    expect(x.buy("p", CACTUS, 39, 1)).toMatchObject({ ok: true });
  });
});

describe("failure test: catalog versions never share a market", () => {
  it("cactus_v1 and cactus_v2 trade separately", () => {
    const x = new TestExchange();
    x.units("s", "cactus_v2", 1);
    x.coins("b", 100);
    x.sell("s", "cactus_v2", 10, 1);
    const r = x.buy("b", "cactus_v1", 50, 1);
    expect(r).toMatchObject({ ok: true, filledQty: 0 });
    expect(x.e.trades).toHaveLength(0);
  });
});

describe("fees", () => {
  it("seller pays a floored fee into the system account; ledger balances", () => {
    const x = new TestExchange({ feeBps: 250 }); // 2.5%
    x.units("s", CACTUS, 3);
    x.coins("b", 1000);
    x.sell("s", CACTUS, 33, 3);
    x.buy("b", CACTUS, 33, 3); // notional 99 -> fee floor(2.475) = 2
    expect(x.coinsOf("s").owned).toBe(97);
    expect(x.coinsOf("SYSTEM_FEES").owned).toBe(2);
    expect(x.coinsOf("b").owned).toBe(901);
  });
});

describe("events for the outbox", () => {
  it("event ids are strictly increasing and every trade has an event", () => {
    const x = new TestExchange();
    x.units("s", CACTUS, 3);
    x.coins("b", 1000);
    x.sell("s", CACTUS, 40, 3);
    x.buy("b", CACTUS, 45, 2);
    const ids = x.e.events.map((ev) => ev.eventId);
    expect(ids).toEqual([...ids].sort((a, b) => a - b));
    expect(new Set(ids).size).toBe(ids.length);
    expect(x.e.events.filter((ev) => ev.type === "TradeExecuted")).toHaveLength(x.e.trades.length);
  });
});

it("key helper is unique", () => {
  expect(key()).not.toBe(key());
});
