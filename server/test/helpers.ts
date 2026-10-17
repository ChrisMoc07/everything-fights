import { expect } from "vitest";
import { Engine, checkInvariants, type CommandResult, type EngineConfig, type Side } from "../src/engine/index.js";

let keyCounter = 0;
export const key = () => `k${++keyCounter}`;

/** Engine wrapper that asserts all invariants after every command. */
export class TestExchange {
  readonly e: Engine;
  constructor(config: Partial<EngineConfig> = {}) {
    this.e = new Engine(config);
  }

  private run(r: CommandResult): CommandResult {
    expect(checkInvariants(this.e)).toEqual([]);
    return r;
  }

  coins(accountId: string, amount: number) {
    return this.run(this.e.execute({ type: "issueCoins", accountId, requestKey: key(), amount, rewardRef: key() }));
  }

  units(accountId: string, market: string, quantity: number) {
    return this.run(
      this.e.execute({ type: "issueUnits", accountId, requestKey: key(), market, quantity, rewardRef: key() }),
    );
  }

  order(accountId: string, side: Side, market: string, limitPrice: number, quantity: number, requestKey = key()) {
    return this.run(this.e.execute({ type: "placeOrder", accountId, requestKey, side, market, limitPrice, quantity }));
  }

  buy(accountId: string, market: string, price: number, qty: number, requestKey?: string) {
    return this.order(accountId, "buy", market, price, qty, requestKey);
  }

  sell(accountId: string, market: string, price: number, qty: number, requestKey?: string) {
    return this.order(accountId, "sell", market, price, qty, requestKey);
  }

  cancel(accountId: string, orderId: string, requestKey = key()) {
    return this.run(this.e.execute({ type: "cancelOrder", accountId, requestKey, orderId }));
  }

  expire(accountId: string, orderId: string) {
    return this.run(this.e.execute({ type: "expireOrder", accountId, requestKey: key(), orderId }));
  }

  coinsOf(id: string) {
    return { ...this.e.coins(id) };
  }

  unitsOf(id: string, market: string) {
    return { ...this.e.holding(id, market) };
  }
}

export function orderId(r: CommandResult): string {
  if (!r.ok || !r.orderId) throw new Error(`expected accepted order, got ${JSON.stringify(r)}`);
  return r.orderId;
}
