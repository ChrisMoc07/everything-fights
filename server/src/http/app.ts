import Fastify, { type FastifyInstance } from "fastify";
import { type AppOptions, makeCtx } from "./context.js";
import { accountRoutes } from "./routes/account.js";
import { adminRoutes } from "./routes/admin.js";
import { arenaRoutes } from "./routes/arena.js";
import { claimRoutes } from "./routes/claims.js";
import { marketRoutes } from "./routes/markets.js";
import { deviceRoutes } from "./routes/devices.js";
import { offerRoutes } from "./routes/offers.js";
import { orderRoutes } from "./routes/orders.js";
import { playerRoutes } from "./routes/players.js";
import { progressRoutes } from "./routes/progress.js";
import { safetyRoutes } from "./routes/safety.js";
import { rateLimit } from "./rateLimit.js";
import { rewardRoutes } from "./routes/rewards.js";
import { sessionRoutes } from "./routes/session.js";

export type { AppOptions } from "./context.js";

export function buildApp(opts: AppOptions): FastifyInstance {
  const app = Fastify({
    logger: opts.logger ?? false,
    bodyLimit: 16 * 1024,
    // behind a load balancer (Fly, Render...) the client's address is in X-Forwarded-For
    trustProxy: opts.trustProxy ?? false,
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

  if (opts.rateLimit) rateLimit(app, opts.rateLimit);

  // healthz: the process is up. readyz: it can also reach the database.
  app.get("/healthz", async () => ({ ok: true }));
  app.get("/readyz", async (_req, reply) => {
    try {
      await opts.db.query("SELECT 1");
      return { ok: true };
    } catch {
      return reply.code(503).send({ ok: false });
    }
  });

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
  safetyRoutes(ctx);
  deviceRoutes(ctx);
  adminRoutes(ctx);
  return app;
}
