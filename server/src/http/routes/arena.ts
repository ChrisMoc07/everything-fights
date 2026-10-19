import type { FastifyReply } from "fastify";
import { ArenaRejected } from "../../service/arena.js";
import { clampInt, type Ctx } from "../context.js";

const STATUS: Record<string, number> = {
  BAD_TEAM: 400,
  UNKNOWN_FIGHTER: 400,
  NOT_OWNED: 409,
  NO_DEFENSE: 409,
  OPPONENT_NOT_FOUND: 404,
  OPPONENT_UNAVAILABLE: 409,
  SELF_FIGHT: 400,
  ARENA_LIMIT_REACHED: 429,
  REQUEST_KEY_REUSED: 422,
};

const teamSchema = { type: "array", minItems: 1, maxItems: 3, items: { type: "string", maxLength: 64 } };

function rejected(reply: FastifyReply, err: unknown) {
  if (err instanceof ArenaRejected) return reply.code(STATUS[err.code] ?? 400).send({ error: err.code });
  throw err;
}

export function arenaRoutes({ app, opts, requireAuth, idempotencyKey }: Ctx) {
  const arena = opts.arena;
  if (!arena) return;

  app.get("/v1/arena/me", { preHandler: requireAuth }, async (req) => arena.profile(req.accountId));

  app.put<{ Body: { team: string[] } }>(
    "/v1/arena/defense",
    {
      preHandler: requireAuth,
      schema: { body: { type: "object", required: ["team"], additionalProperties: false, properties: { team: teamSchema } } },
    },
    async (req, reply) => {
      try {
        return await arena.setDefense(req.accountId, req.body.team);
      } catch (err) {
        return rejected(reply, err);
      }
    },
  );

  app.get("/v1/arena/opponents", { preHandler: requireAuth }, async (req) => ({ opponents: await arena.opponents(req.accountId) }));

  // We pick the seed and run the fight. The phone replays it from the seed.
  app.post<{ Body: { opponent: string; team: string[] } }>(
    "/v1/arena/fights",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["opponent", "team"],
          additionalProperties: false,
          properties: { opponent: { type: "string", maxLength: 64 }, team: teamSchema },
        },
      },
    },
    async (req, reply) => {
      const key = idempotencyKey(req);
      if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
      try {
        const { outcome, replayed } = await arena.fight(req.accountId, req.body.opponent, req.body.team, key);
        if (replayed) reply.header("idempotent-replayed", "true");
        return reply.code(201).send(outcome);
      } catch (err) {
        return rejected(reply, err);
      }
    },
  );

  app.get<{ Params: { id: string } }>("/v1/arena/fights/:id", { preHandler: requireAuth }, async (req, reply) => {
    const id = Number(req.params.id);
    const b = Number.isSafeInteger(id) && id > 0 ? await arena.battle(req.accountId, id) : null;
    return b ?? reply.code(404).send({ error: "NOT_FOUND" });
  });

  app.get<{ Querystring: { limit?: string } }>("/v1/arena/leaderboard", async (req) => ({
    players: await arena.leaderboard(clampInt(req.query.limit, 50, 1, 100)),
    leagues: arena.config.leagues,
  }));
}
