import { SeasonRejected } from "../../service/seasons.js";
import { SetRejected } from "../../service/sets.js";
import type { Ctx } from "../context.js";

// Arena seasons and collection sets: things you finish and get paid for.
export function progressRoutes({ app, opts, requireAuth }: Ctx) {
  const { seasons, sets } = opts;

  if (seasons) {
    app.get("/v1/arena/season", { preHandler: requireAuth }, async (req) => seasons.status(req.accountId));

    app.post("/v1/arena/season/claim", { preHandler: requireAuth }, async (req, reply) => {
      try {
        const { result, replayed } = await seasons.claim(req.accountId);
        if (replayed) reply.header("idempotent-replayed", "true");
        return reply.code(201).send(result);
      } catch (err) {
        if (err instanceof SeasonRejected) return reply.code(409).send({ error: err.code });
        throw err;
      }
    });
  }

  if (sets) {
    app.get("/v1/sets", { preHandler: requireAuth }, async (req) => ({ sets: await sets.status(req.accountId) }));

    app.post<{ Params: { id: string } }>("/v1/sets/:id/claim", { preHandler: requireAuth }, async (req, reply) => {
      try {
        const { set, replayed } = await sets.claim(req.accountId, req.params.id);
        if (replayed) reply.header("idempotent-replayed", "true");
        return reply.code(201).send(set);
      } catch (err) {
        if (err instanceof SetRejected) return reply.code(err.code === "UNKNOWN_SET" ? 404 : 409).send({ error: err.code });
        throw err;
      }
    });
  }
}
