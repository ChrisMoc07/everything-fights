import { publicProfile } from "../../service/players.js";
import type { Ctx } from "../context.js";

// Other players, as anyone signed in can see them. Handy before sending a trade offer.
export function playerRoutes({ app, opts, exchange, requireAuth }: Ctx) {
  const { catalog, arena } = opts;
  if (!catalog) return;

  app.get<{ Params: { id: string } }>("/v1/players/:id", { preHandler: requireAuth }, async (req, reply) => {
    const p = await publicProfile(exchange, catalog, arena, req.params.id);
    return p ?? reply.code(404).send({ error: "PLAYER_NOT_FOUND" });
  });
}
