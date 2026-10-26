import Fastify, { type FastifyInstance } from "fastify";
import { type AppOptions, makeCtx } from "./context.js";
import { accountRoutes } from "./routes/account.js";
import { adminRoutes } from "./routes/admin.js";
import { arenaRoutes } from "./routes/arena.js";
import { claimRoutes } from "./routes/claims.js";
import { marketRoutes } from "./routes/markets.js";
import { offerRoutes } from "./routes/offers.js";
import { orderRoutes } from "./routes/orders.js";
import { playerRoutes } from "./routes/players.js";
import { progressRoutes } from "./routes/progress.js";
import { rewardRoutes } from "./routes/rewards.js";
import { sessionRoutes } from "./routes/session.js";

export type { AppOptions } from "./context.js";

export function buildApp(opts: AppOptions): FastifyInstance {
  const app = Fastify({
    logger: opts.logger ?? false,
    bodyLimit: 16 * 1024,
    // strict input: unknown fields and wrong types are errors, not silently fixed
    ajv: { customOptions: { removeAdditional: false, coerceTypes: false } },
  });

  app.setErrorHandler((err, _req, reply) => {
    const e = err as { validation?: unknown; statusCode?: number; message?: string };
    if (e.validation) return reply.code(400).send({ error: "INVALID_REQUEST", detail: e.message });
    if (e.statusCode && e.statusCode < 500) return reply.code(e.statusCode).send({ error: "BAD_REQUEST" });
    app.log.error(err);
    return reply.code(500).send({ error: "INTERNAL" });
  });

  app.get("/healthz", async () => ({ ok: true }));

  const ctx = makeCtx(app, opts);
  sessionRoutes(ctx);
  accountRoutes(ctx);
  orderRoutes(ctx);
  claimRoutes(ctx);
  marketRoutes(ctx);
  rewardRoutes(ctx);
  arenaRoutes(ctx);
  progressRoutes(ctx);
  offerRoutes(ctx);
  playerRoutes(ctx);
  adminRoutes(ctx);
  return app;
}
