import { timingSafeEqual } from "node:crypto";
import Fastify, { type FastifyInstance, type FastifyReply, type FastifyRequest } from "fastify";
import type { Db } from "../db/db.js";
import type { CommandResult, EngineEvent, RejectCode, Trade } from "../engine/index.js";
import { authenticate, createSession, isValidPlayerId, revokeSession } from "../service/auth.js";
import { type Catalog, marketFor } from "../catalog.js";
import { ClaimLedger, utcDay } from "../service/claims.js";
import type { Exchange } from "../service/exchange.js";

export interface AppOptions {
  db: Db;
  exchange: Exchange;
  /** Enables POST /v1/dev/login (log in as any player id, no password). Never in production. */
  devLogin?: boolean;
  /** Secret for /v1/admin/* (server-side issuance). Admin routes are off when unset. */
  adminKey?: string;
  /** Coins every new player starts with. */
  starterCoins?: number;
  /** Fighter catalog; enables scan claims. */
  catalog?: Catalog;
  /** Scan claims per player per UTC day (loaded from the command log). */
  claims?: ClaimLedger;
  /** Clock, injectable for tests. */
  now?: () => Date;
  logger?: boolean;
}

const STATUS: Partial<Record<RejectCode, number>> = {
  ACCOUNT_NOT_FOUND: 404,
  ORDER_NOT_FOUND: 404,
  INSUFFICIENT_COINS: 409,
  INSUFFICIENT_UNITS: 409,
  SELF_TRADE: 409,
  ORDER_NOT_OPEN: 409,
  DUPLICATE_REWARD: 409,
  REQUEST_KEY_REUSED: 422,
};
const EXTRA_STATUS: Record<string, number> = { SCAN_LIMIT_REACHED: 429, UNKNOWN_FIGHTER: 400 };

declare module "fastify" {
  interface FastifyRequest {
    accountId: string;
  }
}

export function buildApp(opts: AppOptions): FastifyInstance {
  const { db, exchange } = opts;
  const starterCoins = opts.starterCoins ?? 500;
  const app = Fastify({
    logger: opts.logger ?? false,
    bodyLimit: 16 * 1024,
    // Strict input: reject unknown fields and wrong types instead of silently fixing them.
    ajv: { customOptions: { removeAdditional: false, coerceTypes: false } },
  });

  const requireAuth = async (req: FastifyRequest, reply: FastifyReply) => {
    const id = await authenticate(db, req.headers.authorization);
    if (!id) return reply.code(401).send({ error: "UNAUTHORIZED" });
    req.accountId = id;
  };

  const idempotencyKey = (req: FastifyRequest): string | null => {
    const k = req.headers["idempotency-key"];
    return typeof k === "string" && k.length >= 1 && k.length <= 128 ? k : null;
  };

  const send = (reply: FastifyReply, r: CommandResult, okStatus = 200) => {
    if (r.replayed) reply.header("idempotent-replayed", "true");
    if (r.ok) {
      const { ok: _ok, replayed: _r, ...body } = r;
      return reply.code(okStatus).send(body);
    }
    return reply.code(STATUS[r.code] ?? EXTRA_STATUS[r.code] ?? 400).send({ error: r.code });
  };

  app.get("/healthz", async () => ({ ok: true }));

  // ------------------------------------------------------------------ sessions

  if (opts.devLogin) {
    app.post<{ Body: { playerId: string } }>(
      "/v1/dev/login",
      { schema: { body: { type: "object", required: ["playerId"], properties: { playerId: { type: "string" } } } } },
      async (req, reply) => {
        const playerId = req.body.playerId;
        if (!isValidPlayerId(playerId)) return reply.code(400).send({ error: "INVALID_PLAYER_ID" });
        await grantStarter(playerId);
        const s = await createSession(db, playerId);
        return { token: s.token, expiresAt: s.expiresAt.toISOString(), playerId };
      },
    );
  }

  /** Idempotent: the reward ref makes a second grant impossible. */
  async function grantStarter(playerId: string) {
    if (starterCoins <= 0) return;
    await exchange.execute({
      type: "issueCoins",
      accountId: playerId,
      requestKey: `starter:${playerId}`,
      amount: starterCoins,
      rewardRef: `starter:${playerId}`,
    });
  }

  app.post("/v1/logout", async (req, reply) => {
    await revokeSession(db, req.headers.authorization);
    return reply.code(204).send();
  });

  // ------------------------------------------------------------------ player: account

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
    const limit = Math.min(Math.max(Number(req.query.limit) || 50, 1), 200);
    const mine = [...exchange.state.orders.values()].filter((o) => o.accountId === req.accountId);
    return { orders: mine.slice(-limit).reverse().map(publicOrder) };
  });

  /** Events that concern the caller, after a cursor. Clients dedupe by eventId. */
  app.get<{ Querystring: { after?: number; limit?: number } }>(
    "/v1/me/events",
    { preHandler: requireAuth },
    async (req) => {
      const after = Number(req.query.after) || 0;
      const limit = Math.min(Math.max(Number(req.query.limit) || 100, 1), 500);
      const e = exchange.state;
      const out: unknown[] = [];
      for (const ev of e.events) {
        if (ev.eventId <= after) continue;
        const view = eventFor(ev, req.accountId, (id) => e.orders.get(id)?.accountId);
        if (view) out.push(view);
        if (out.length >= limit) break;
      }
      return { events: out, cursor: (out.at(-1) as { eventId?: number } | undefined)?.eventId ?? after };
    },
  );

  // ------------------------------------------------------------------ player: trading

  app.post<{ Body: { market: string; side: "buy" | "sell"; price: number; quantity: number } }>(
    "/v1/orders",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["market", "side", "price", "quantity"],
          additionalProperties: false,
          properties: {
            market: { type: "string" },
            side: { type: "string", enum: ["buy", "sell"] },
            price: { type: "integer" },
            quantity: { type: "integer" },
          },
        },
      },
    },
    async (req, reply) => {
      const key = idempotencyKey(req);
      if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
      const r = await exchange.execute({
        type: "placeOrder",
        accountId: req.accountId, // always the authenticated player, never from the body
        requestKey: key,
        market: req.body.market,
        side: req.body.side,
        limitPrice: req.body.price,
        quantity: req.body.quantity,
      });
      return send(reply, r, 201);
    },
  );

  app.delete<{ Params: { id: string } }>("/v1/orders/:id", { preHandler: requireAuth }, async (req, reply) => {
    const key = idempotencyKey(req);
    if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
    const r = await exchange.execute({
      type: "cancelOrder",
      accountId: req.accountId,
      requestKey: key,
      orderId: req.params.id,
    });
    return send(reply, r);
  });

  // ------------------------------------------------------------------ scan claims

  if (opts.catalog && opts.claims) {
    const catalog = opts.catalog;
    const ledger = opts.claims;
    const now = opts.now ?? (() => new Date());

    /**
     * Turns a scan into one tradable unit. The claim id doubles as the idempotency key, so a
     * retried claim can never mint twice. The daily allowance is enforced here, on the server.
     */
    app.post<{ Body: { fighterType: string; claimId: string } }>(
      "/v1/claims/scan",
      {
        preHandler: requireAuth,
        schema: {
          body: {
            type: "object",
            required: ["fighterType", "claimId"],
            additionalProperties: false,
            properties: {
              fighterType: { type: "string", maxLength: 64 },
              claimId: { type: "string", minLength: 8, maxLength: 100 },
            },
          },
        },
      },
      async (req, reply) => {
        const player = req.accountId;
        const market = marketFor(catalog, req.body.fighterType);
        if (!market) return reply.code(400).send({ error: "UNKNOWN_FIGHTER" });
        const day = utcDay(now());
        let reserved = false;
        let r;
        try {
          r = await exchange.execute(
            {
              type: "issueUnits",
              accountId: player,
              requestKey: `claim:${req.body.claimId}`,
              market,
              quantity: 1,
              rewardRef: `scan:${player}:${req.body.claimId}`,
            },
            () => {
              if (ledger.left(player, day) <= 0) return "SCAN_LIMIT_REACHED";
              ledger.record(player, day);
              reserved = true;
              return null;
            },
          );
        } catch (err) {
          if (reserved) ledger.release(player, day);
          throw err;
        }
        if (reserved && !r.ok) ledger.release(player, day);
        if (!r.ok) return send(reply, r);
        if (r.replayed) reply.header("idempotent-replayed", "true");
        return reply.code(201).send({ seq: r.seq, market, claimsLeftToday: ledger.left(player, day) });
      },
    );

    app.get("/v1/me/claims", { preHandler: requireAuth }, async (req) => ({
      perDay: ledger.perDay,
      leftToday: ledger.left(req.accountId, utcDay(now())),
    }));

    app.get("/v1/catalog", async () => ({ version: catalog.version, gameplayVersion: catalog.gameplayVersion, types: catalog.types.length }));
  }

  // ------------------------------------------------------------------ public market data

  app.get<{ Params: { market: string }; Querystring: { depth?: number; trades?: number } }>(
    "/v1/markets/:market",
    async (req) => {
      const e = exchange.state;
      const book = e.books.get(req.params.market);
      const depth = Math.min(Math.max(Number(req.query.depth) || 10, 1), 50);
      const nTrades = Math.min(Math.max(Number(req.query.trades) || 20, 0), 100);
      const recent: Trade[] = [];
      for (let i = e.trades.length - 1; i >= 0 && recent.length < nTrades; i--) {
        const t = e.trades[i]!;
        if (t.market === req.params.market) recent.push(t);
      }
      return {
        market: req.params.market,
        bids: levels(book?.bids ?? [], depth),
        asks: levels(book?.asks ?? [], depth),
        // anonymous: no account ids
        recentTrades: recent.map((t) => ({ id: t.id, seq: t.seq, price: t.price, quantity: t.quantity })),
      };
    },
  );

  // ------------------------------------------------------------------ server-side issuance

  if (opts.adminKey) {
    const expected = Buffer.from(opts.adminKey);
    const requireAdmin = async (req: FastifyRequest, reply: FastifyReply) => {
      const got = Buffer.from(String(req.headers["x-admin-key"] ?? ""));
      if (got.length !== expected.length || !timingSafeEqual(got, expected)) {
        return reply.code(401).send({ error: "UNAUTHORIZED" });
      }
    };
    app.post<{
      Body: { playerId: string; kind: "coins" | "units"; amount: number; market?: string; rewardRef: string };
    }>(
      "/v1/admin/issue",
      {
        preHandler: requireAdmin,
        schema: {
          body: {
            type: "object",
            required: ["playerId", "kind", "amount", "rewardRef"],
            additionalProperties: false,
            properties: {
              playerId: { type: "string" },
              kind: { type: "string", enum: ["coins", "units"] },
              amount: { type: "integer" },
              market: { type: "string" },
              rewardRef: { type: "string" },
            },
          },
        },
      },
      async (req, reply) => {
        const b = req.body;
        if (!isValidPlayerId(b.playerId)) return reply.code(400).send({ error: "INVALID_PLAYER_ID" });
        const r =
          b.kind === "coins"
            ? await exchange.execute({
                type: "issueCoins",
                accountId: b.playerId,
                requestKey: `issue:${b.rewardRef}`,
                amount: b.amount,
                rewardRef: b.rewardRef,
              })
            : await exchange.execute({
                type: "issueUnits",
                accountId: b.playerId,
                requestKey: `issue:${b.rewardRef}`,
                market: b.market ?? "",
                quantity: b.amount,
                rewardRef: b.rewardRef,
              });
        return send(reply, r, 201);
      },
    );
  }

  app.setErrorHandler((err, _req, reply) => {
    const e = err as { validation?: unknown; statusCode?: number; message?: string };
    if (e.validation) return reply.code(400).send({ error: "INVALID_REQUEST", detail: e.message });
    if (e.statusCode && e.statusCode < 500) return reply.code(e.statusCode).send({ error: "BAD_REQUEST" });
    app.log.error(err);
    return reply.code(500).send({ error: "INTERNAL" });
  });

  return app;
}

function publicOrder(o: {
  id: string;
  market: string;
  side: string;
  limitPrice: number;
  originalQty: number;
  remainingQty: number;
  state: string;
  seq: number;
}) {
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

function levels(orders: { limitPrice: number; remainingQty: number }[], depth: number) {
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

/** The caller's view of an event, or null if it doesn't concern them. Never leaks other players' ids. */
function eventFor(ev: EngineEvent, me: string, ownerOf: (orderId: string) => string | undefined): unknown {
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
      return ev.accountId === me
        ? { eventId: ev.eventId, type: ev.type, market: ev.market, quantity: ev.quantity }
        : null;
  }
}
