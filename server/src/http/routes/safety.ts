import type { FastifyReply } from "fastify";
import { SafetyRejected } from "../../service/safety.js";
import type { Ctx } from "../context.js";

const STATUS: Record<string, number> = { SELF: 400, PLAYER_NOT_FOUND: 404, TOO_MANY_REPORTS: 429 };

function rejected(reply: FastifyReply, err: unknown) {
  if (err instanceof SafetyRejected) return reply.code(STATUS[err.code] ?? 400).send({ error: err.code });
  throw err;
}

// Block and report. Moderators read reports with the admin key.
export function safetyRoutes({ app, opts, requireAuth }: Ctx) {
  const safety = opts.safety;
  if (!safety) return;

  app.get("/v1/blocks", { preHandler: requireAuth }, async (req) => ({ blocked: await safety.blocked(req.accountId) }));

  app.put<{ Params: { player: string } }>("/v1/blocks/:player", { preHandler: requireAuth }, async (req, reply) => {
    try {
      await safety.block(req.accountId, req.params.player);
      return reply.code(204).send();
    } catch (err) {
      return rejected(reply, err);
    }
  });

  app.delete<{ Params: { player: string } }>("/v1/blocks/:player", { preHandler: requireAuth }, async (req, reply) => {
    await safety.unblock(req.accountId, req.params.player);
    return reply.code(204).send();
  });

  app.post<{ Body: { player: string; reason: "scam" | "offensive" | "cheating" | "other"; detail?: string; offerId?: number } }>(
    "/v1/reports",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["player", "reason"],
          additionalProperties: false,
          properties: {
            player: { type: "string", maxLength: 64 },
            reason: { type: "string", enum: ["scam", "offensive", "cheating", "other"] },
            detail: { type: "string", maxLength: 500 },
            offerId: { type: "integer", minimum: 1 },
          },
        },
      },
    },
    async (req, reply) => {
      try {
        const b = req.body;
        return reply.code(201).send(await safety.report(req.accountId, b.player, b.reason, b.detail, b.offerId));
      } catch (err) {
        return rejected(reply, err);
      }
    },
  );
}
