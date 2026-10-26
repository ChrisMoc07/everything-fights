import { timingSafeEqual } from "node:crypto";
import type { FastifyReply, FastifyRequest } from "fastify";
import { isValidPlayerId } from "../../service/auth.js";
import type { Ctx } from "../context.js";

// Server-side issuance (events, prizes). Off unless ADMIN_KEY is set.
export function adminRoutes({ app, opts, exchange, send }: Ctx) {
  if (!opts.adminKey) return;
  const expected = Buffer.from(opts.adminKey);

  const requireAdmin = async (req: FastifyRequest, reply: FastifyReply) => {
    const got = Buffer.from(String(req.headers["x-admin-key"] ?? ""));
    if (got.length !== expected.length || !timingSafeEqual(got, expected)) {
      return reply.code(401).send({ error: "UNAUTHORIZED" });
    }
  };

  app.post<{ Body: { playerId: string; kind: "coins" | "units"; amount: number; market?: string; rewardRef: string } }>(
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
      const base = { accountId: b.playerId, requestKey: `issue:${b.rewardRef}`, rewardRef: b.rewardRef };
      const r =
        b.kind === "coins"
          ? await exchange.execute({ type: "issueCoins", ...base, amount: b.amount })
          : await exchange.execute({ type: "issueUnits", ...base, market: b.market ?? "", quantity: b.amount });
      return send(reply, r, 201);
    },
  );

  // Most-reported players, for moderation.
  app.get("/v1/admin/reports", { preHandler: requireAdmin }, async () => ({ players: (await opts.safety?.summary()) ?? [] }));
}
