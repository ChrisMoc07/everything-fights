import type { Order } from "./types.js";

/**
 * One market's order book. Bids sorted best-first (price desc, seq asc);
 * asks sorted best-first (price asc, seq asc). Index 0 is always the best order.
 *
 * Sorted arrays are simple and correct for a small game exchange. If load tests show
 * this is the bottleneck, swap in price-level maps without changing the engine API.
 */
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
