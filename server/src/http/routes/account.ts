import { activity } from "../../service/activity.js";
import { clampInt, type Ctx } from "../context.js";
import { eventFor, publicOrder } from "../views.js";

export function accountRoutes({ app, db, exchange, requireAuth }: Ctx) {
  app.get("/v1/me", { preHandler: requireAuth }, async (req) => {
    const e = exchange.state;
    const id = req.accountId;
    const c = e.coins(id);
    const acct = e.accounts.get(id);
    return {
      playerId: id,
      coins: { owned: c.owned, reserved: c.reserved, available: c.owned - c.reserved },
      holdings: acct
        ? [...acct.units.entries()]
            .filter(([, h]) => h.owned > 0)
            .map(([market, h]) => ({ market, owned: h.owned, reserved: h.reserved, available: h.owned - h.reserved }))
        : [],
      openOrders: [...e.orders.values()]
        .filter((o) => o.accountId === id && (o.state === "open" || o.state === "partially_filled"))
        .map(publicOrder),
    };
  });

  app.get<{ Querystring: { limit?: number } }>("/v1/me/orders", { preHandler: requireAuth }, async (req) => {
    const limit = clampInt(req.query.limit, 50, 1, 200);
    const mine = [...exchange.state.orders.values()].filter((o) => o.accountId === req.accountId);
    return { orders: mine.slice(-limit).reverse().map(publicOrder) };
  });

  // Events after a cursor. Clients dedupe by eventId.
  app.get<{ Querystring: { after?: number; limit?: number } }>("/v1/me/events", { preHandler: requireAuth }, async (req) => {
    const after = Number(req.query.after) || 0;
    const limit = clampInt(req.query.limit, 100, 1, 500);
    const e = exchange.state;
    const out: unknown[] = [];
    for (const ev of e.events) {
      if (ev.eventId <= after) continue;
      const view = eventFor(ev, req.accountId, (id) => e.orders.get(id)?.accountId);
      if (view) out.push(view);
      if (out.length >= limit) break;
    }
    return { events: out, cursor: (out.at(-1) as { eventId?: number } | undefined)?.eventId ?? after };
  });

  // Everything that happened to you, newest first: trades, rewards, arena fights.
  app.get<{ Querystring: { limit?: string } }>("/v1/me/activity", { preHandler: requireAuth }, async (req) => ({
    items: await activity(db, req.accountId, clampInt(req.query.limit, 50, 1, 200)),
  }));
}
