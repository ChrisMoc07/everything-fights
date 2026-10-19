import { marketFor } from "../../catalog.js";
import type { Trade } from "../../engine/index.js";
import { authenticate } from "../../service/auth.js";
import { candles, leaderboard, overview } from "../../service/marketdata.js";
import { clampInt, type Ctx } from "../context.js";
import { levels } from "../views.js";

const BUCKETS = [300, 900, 3600, 14400, 86400];

// Public market data. No account ids anywhere.
export function marketRoutes({ app, opts, db, exchange, now }: Ctx) {
  app.get<{ Params: { market: string }; Querystring: { depth?: number; trades?: number } }>("/v1/markets/:market", async (req) => {
    const e = exchange.state;
    const book = e.books.get(req.params.market);
    const depth = clampInt(req.query.depth, 10, 1, 50);
    const nTrades = clampInt(req.query.trades, 20, 0, 100);
    const recent: Trade[] = [];
    for (let i = e.trades.length - 1; i >= 0 && recent.length < nTrades; i--) {
      const t = e.trades[i]!;
      if (t.market === req.params.market) recent.push(t);
    }
    return {
      market: req.params.market,
      bids: levels(book?.bids ?? [], depth),
      asks: levels(book?.asks ?? [], depth),
      recentTrades: recent.map((t) => ({ id: t.id, seq: t.seq, price: t.price, quantity: t.quantity })),
    };
  });

  app.get<{ Params: { market: string }; Querystring: { bucket?: string; limit?: string } }>(
    "/v1/markets/:market/history",
    async (req, reply) => {
      const bucket = Number(req.query.bucket ?? 3600);
      if (!BUCKETS.includes(bucket)) return reply.code(400).send({ error: "BAD_BUCKET", allowed: BUCKETS });
      const limit = clampInt(req.query.limit, 48, 1, 200);
      return { market: req.params.market, bucket, candles: await candles(db, req.params.market, bucket, limit, now()) };
    },
  );

  app.get("/v1/markets", async () => {
    const names = opts.catalog ? opts.catalog.types.map((t) => marketFor(opts.catalog!, t.id)!) : [...exchange.state.books.keys()].sort();
    return { markets: await overview(db, exchange.state, names, now()) };
  });

  // Top collectors. If you're signed in you also get your own row, even outside the top.
  app.get<{ Querystring: { limit?: string } }>("/v1/leaderboard", async (req) => {
    const limit = clampInt(req.query.limit, 20, 1, 100);
    const all = leaderboard(exchange.state, Number.MAX_SAFE_INTEGER);
    const me = req.headers.authorization ? await authenticate(db, req.headers.authorization) : null;
    return { players: all.slice(0, limit), me: me ? (all.find((r) => r.playerId === me) ?? null) : null };
  });
}
