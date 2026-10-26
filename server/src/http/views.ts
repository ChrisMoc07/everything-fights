import type { EngineEvent } from "../engine/index.js";

// What the API shows of internal objects. Nothing here ever exposes another player's id.

interface OrderLike {
  id: string;
  market: string;
  side: string;
  limitPrice: number;
  originalQty: number;
  remainingQty: number;
  state: string;
  seq: number;
}

export function publicOrder(o: OrderLike) {
  return {
    id: o.id,
    market: o.market,
    side: o.side,
    price: o.limitPrice,
    quantity: o.originalQty,
    remaining: o.remainingQty,
    state: o.state,
    seq: o.seq,
  };
}

/** Collapse resting orders into price levels, best first. */
export function levels(orders: { limitPrice: number; remainingQty: number }[], depth: number) {
  const out: { price: number; quantity: number; orders: number }[] = [];
  for (const o of orders) {
    const last = out.at(-1);
    if (last && last.price === o.limitPrice) {
      last.quantity += o.remainingQty;
      last.orders += 1;
    } else {
      if (out.length === depth) break;
      out.push({ price: o.limitPrice, quantity: o.remainingQty, orders: 1 });
    }
  }
  return out;
}

/** One event as `me` sees it, or null if it isn't theirs. */
export function eventFor(ev: EngineEvent, me: string, ownerOf: (orderId: string) => string | undefined): unknown {
  switch (ev.type) {
    case "OrderAccepted":
      return ev.order.accountId === me ? { eventId: ev.eventId, type: ev.type, order: publicOrder(ev.order) } : null;
    case "TradeExecuted": {
      const t = ev.trade;
      if (t.buyerId !== me && t.sellerId !== me) return null;
      const side = t.buyerId === me ? "buy" : "sell";
      return {
        eventId: ev.eventId,
        type: ev.type,
        trade: {
          id: t.id,
          market: t.market,
          side,
          orderId: side === "buy" ? t.buyOrderId : t.sellOrderId,
          price: t.price,
          quantity: t.quantity,
          fee: side === "sell" ? t.fee : 0,
        },
      };
    }
    case "OrderCanceled":
    case "OrderExpired":
      return ownerOf(ev.orderId) === me
        ? { eventId: ev.eventId, type: ev.type, orderId: ev.orderId, releasedQty: ev.releasedQty }
        : null;
    case "CoinsIssued":
      return ev.accountId === me ? { eventId: ev.eventId, type: ev.type, amount: ev.amount } : null;
    case "UnitsIssued":
      return ev.accountId === me ? { eventId: ev.eventId, type: ev.type, market: ev.market, quantity: ev.quantity } : null;
    case "SwapSettled": {
      // shown from your side: what you gave and what you got
      if (ev.accountId !== me && ev.counterpartyId !== me) return null;
      const accepted = ev.accountId === me;
      return {
        eventId: ev.eventId,
        type: ev.type,
        swapId: ev.swapId,
        with: accepted ? ev.counterpartyId : ev.accountId,
        gave: accepted ? ev.give : ev.get,
        got: accepted ? ev.get : ev.give,
      };
    }
  }
}
