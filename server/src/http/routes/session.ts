import { createSession, isValidPlayerId, revokeSession } from "../../service/auth.js";
import type { Ctx } from "../context.js";

export function sessionRoutes({ app, opts, db, exchange }: Ctx) {
  const starterCoins = opts.starterCoins ?? 500;

  // Safe to call on every login: the reward ref means it can only ever pay out once.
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

  app.post("/v1/logout", async (req, reply) => {
    await revokeSession(db, req.headers.authorization);
    return reply.code(204).send();
  });
}
