import fc from "fast-check";
import { describe, expect, it } from "vitest";
import { type Command, Engine, checkInvariants, snapshot } from "../src/engine/index.js";

const ACCOUNTS = ["a", "b", "c", "d"];
const MARKETS = ["cactus_v1", "guitar_v1"];

/** Random command; order ids are picked by index into whatever orders exist at run time. */
type Step =
  | { kind: "coins"; acct: number; amount: number }
  | { kind: "units"; acct: number; market: number; qty: number }
  | { kind: "order"; acct: number; market: number; buy: boolean; price: number; qty: number }
  | { kind: "cancel"; acct: number; pick: number }
  | { kind: "expire"; pick: number }
  | { kind: "retry"; back: number }
  | { kind: "swap"; acct: number; other: number; giveCoins: number; getQty: number; market: number }
  | { kind: "garbage"; acct: number; price: number; qty: number };

const step: fc.Arbitrary<Step> = fc.oneof(
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("coins" as const), acct: fc.nat(3), amount: fc.integer({ min: 1, max: 500 }) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("units" as const), acct: fc.nat(3), market: fc.nat(1), qty: fc.integer({ min: 1, max: 5 }) }) },
  {
    weight: 8,
    arbitrary: fc.record({
      kind: fc.constant("order" as const),
      acct: fc.nat(3),
      market: fc.nat(1),
      buy: fc.boolean(),
      price: fc.integer({ min: 1, max: 20 }), // narrow range => lots of crossing
      qty: fc.integer({ min: 1, max: 6 }),
    }),
  },
  { weight: 3, arbitrary: fc.record({ kind: fc.constant("cancel" as const), acct: fc.nat(3), pick: fc.nat(50) }) },
  { weight: 1, arbitrary: fc.record({ kind: fc.constant("expire" as const), pick: fc.nat(50) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("retry" as const), back: fc.nat(10) }) },
  {
    weight: 2,
    arbitrary: fc.record({
      kind: fc.constant("swap" as const),
      acct: fc.nat(3),
      other: fc.nat(3),
      giveCoins: fc.integer({ min: 0, max: 200 }),
      getQty: fc.integer({ min: 0, max: 4 }),
      market: fc.nat(1),
    }),
  },
  {
    weight: 1,
    arbitrary: fc.record({
      kind: fc.constant("garbage" as const),
      acct: fc.nat(3),
      price: fc.oneof(fc.constant(0), fc.constant(-1), fc.constant(1.5), fc.constant(Number.NaN), fc.integer()),
      qty: fc.oneof(fc.constant(0), fc.constant(2.5), fc.integer()),
    }),
  },
);

function toCommand(e: Engine, s: Step, i: number, sent: Command[]): Command | null {
  const k = `r${i}`;
  const orderIds = [...e.orders.keys()];
  switch (s.kind) {
    case "coins":
      return { type: "issueCoins", accountId: ACCOUNTS[s.acct]!, requestKey: k, amount: s.amount, rewardRef: k };
    case "units":
      return { type: "issueUnits", accountId: ACCOUNTS[s.acct]!, requestKey: k, market: MARKETS[s.market]!, quantity: s.qty, rewardRef: k };
    case "order":
      return {
        type: "placeOrder",
        accountId: ACCOUNTS[s.acct]!,
        requestKey: k,
        market: MARKETS[s.market]!,
        side: s.buy ? "buy" : "sell",
        limitPrice: s.price,
        quantity: s.qty,
      };
    case "cancel": {
      // sometimes the owner, sometimes someone else (forged)
      if (orderIds.length === 0) return null;
      return { type: "cancelOrder", accountId: ACCOUNTS[s.acct]!, requestKey: k, orderId: orderIds[s.pick % orderIds.length]! };
    }
    case "expire": {
      if (orderIds.length === 0) return null;
      const o = e.orders.get(orderIds[s.pick % orderIds.length]!)!;
      return { type: "expireOrder", accountId: o.accountId, requestKey: k, orderId: o.id };
    }
    case "swap":
      // coins for units; often short on one side, sometimes with yourself
      return {
        type: "swap",
        accountId: ACCOUNTS[s.acct]!,
        requestKey: k,
        swapId: k,
        counterpartyId: ACCOUNTS[s.other]!,
        give: { coins: s.giveCoins, units: {} },
        get: { coins: 0, units: s.getQty ? { [MARKETS[s.market]!]: s.getQty } : {} },
      };
    case "retry":
      // resend an earlier command verbatim (lost-response retry)
      return sent.length ? sent[Math.max(0, sent.length - 1 - s.back)]! : null;
    case "garbage":
      return {
        type: "placeOrder",
        accountId: ACCOUNTS[s.acct]!,
        requestKey: k,
        market: MARKETS[0]!,
        side: "buy",
        limitPrice: s.price,
        quantity: s.qty,
      };
  }
}

describe("randomized command sequences", () => {
  it("every invariant holds after every command", () => {
    fc.assert(
      fc.property(fc.array(step, { minLength: 1, maxLength: 120 }), fc.integer({ min: 0, max: 500 }), (steps, feeBps) => {
        const e = new Engine({ feeBps });
        const sent: Command[] = [];
        steps.forEach((s, i) => {
          const cmd = toCommand(e, s, i, sent);
          if (!cmd) return;
          e.execute(cmd);
          sent.push(cmd);
          const violations = checkInvariants(e);
          if (violations.length) throw new Error(`after step ${i} (${JSON.stringify(cmd)}): ${violations.join("; ")}`);
        });
      }),
      { numRuns: 2000 },
    );
  });

  it("retrying any command never changes state", () => {
    fc.assert(
      fc.property(fc.array(step, { minLength: 1, maxLength: 60 }), (steps) => {
        const e = new Engine();
        const sent: Command[] = [];
        steps.forEach((s, i) => {
          const cmd = toCommand(e, s, i, sent);
          if (!cmd) return;
          e.execute(cmd);
          sent.push(cmd);
        });
        const before = snapshot(e);
        for (const cmd of sent) e.execute(cmd);
        expect(snapshot(e)).toEqual(before);
      }),
      { numRuns: 500 },
    );
  });

  it("replaying the command log rebuilds identical state", () => {
    fc.assert(
      fc.property(fc.array(step, { minLength: 1, maxLength: 80 }), fc.integer({ min: 0, max: 500 }), (steps, feeBps) => {
        const e = new Engine({ feeBps });
        const sent: Command[] = [];
        steps.forEach((s, i) => {
          const cmd = toCommand(e, s, i, sent);
          if (!cmd) return;
          e.execute(cmd);
          sent.push(cmd);
        });
        const rebuilt = new Engine({ feeBps });
        for (const cmd of e.commandLog) rebuilt.execute(cmd);
        expect(snapshot(rebuilt)).toEqual(snapshot(e));
      }),
      { numRuns: 500 },
    );
  });

  it("every trade executes at the resting order's price, within both limits", () => {
    fc.assert(
      fc.property(fc.array(step, { minLength: 1, maxLength: 80 }), (steps) => {
        const e = new Engine();
        const sent: Command[] = [];
        steps.forEach((s, i) => {
          const cmd = toCommand(e, s, i, sent);
          if (!cmd) return;
          e.execute(cmd);
          sent.push(cmd);
        });
        for (const t of e.trades) {
          const buy = e.orders.get(t.buyOrderId)!;
          const sell = e.orders.get(t.sellOrderId)!;
          const resting = buy.seq < sell.seq ? buy : sell;
          expect(t.price).toBe(resting.limitPrice);
          expect(t.price).toBeLessThanOrEqual(buy.limitPrice);
          expect(t.price).toBeGreaterThanOrEqual(sell.limitPrice);
          expect(buy.accountId).not.toBe(sell.accountId);
        }
      }),
      { numRuns: 500 },
    );
  });
});
