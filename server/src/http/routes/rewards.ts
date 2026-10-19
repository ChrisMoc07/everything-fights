import type { Ctx } from "../context.js";

export function rewardRoutes({ app, opts, now, requireAuth }: Ctx) {
  const rewards = opts.rewards;
  if (!rewards) return;

  app.get("/v1/rewards/daily", { preHandler: requireAuth }, async (req) => rewards.status(req.accountId, now()));

  // Claim today's coins. Safe to retry: the second call gets the same answer, no extra coins.
  app.post("/v1/rewards/daily", { preHandler: requireAuth }, async (req, reply) => {
    const { status, replayed } = await rewards.claim(req.accountId, now());
    if (replayed) reply.header("idempotent-replayed", "true");
    return reply.code(201).send(status);
  });
}
