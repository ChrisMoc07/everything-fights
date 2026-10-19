import type { Order } from "./types.js";

// One market's book. Both sides are kept best-first, so index 0 is always the best order.
// Plain sorted arrays are plenty for a game this size; swap in price-level maps if load tests say so.
export class OrderBook {
  readonly bids: Order[] = [];
  readonly asks: Order[] = [];

  constructor(readonly market: string) {}

  insert(order: Order): void {
    const list = order.side === "buy" ? this.bids : this.asks;
    const better = order.side === "buy" ? bidBefore : askBefore;
    // binary search for first index where `order` comes before list[i]
    let lo = 0;
    let hi = list.length;
    while (lo < hi) {
      const mid = (lo + hi) >>> 1;
      if (better(order, list[mid]!)) hi = mid;
      else lo = mid + 1;
    }
    list.splice(lo, 0, order);
  }

  remove(order: Order): boolean {
    const list = order.side === "buy" ? this.bids : this.asks;
    const i = list.indexOf(order);
    if (i === -1) return false;
    list.splice(i, 1);
    return true;
  }

  bestBid(): Order | undefined {
    return this.bids[0];
  }

  bestAsk(): Order | undefined {
    return this.asks[0];
  }
}

function bidBefore(a: Order, b: Order): boolean {
  return a.limitPrice > b.limitPrice || (a.limitPrice === b.limitPrice && a.seq < b.seq);
}

function askBefore(a: Order, b: Order): boolean {
  return a.limitPrice < b.limitPrice || (a.limitPrice === b.limitPrice && a.seq < b.seq);
}
