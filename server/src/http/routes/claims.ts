import { marketFor } from "../../catalog.js";
import { utcDay } from "../../service/claims.js";
import type { Ctx } from "../context.js";

export function claimRoutes({ app, opts, exchange, now, requireAuth, send }: Ctx) {
  const { catalog, claims: ledger } = opts;
  if (!catalog || !ledger) return;

  // A scan becomes one tradable unit. The claim id doubles as the idempotency key, so a
  // retried claim can't mint twice, and the daily allowance is counted here, not on the phone.
  app.post<{ Body: { fighterType: string; claimId: string } }>(
    "/v1/claims/scan",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["fighterType", "claimId"],
          additionalProperties: false,
          properties: {
            fighterType: { type: "string", maxLength: 64 },
            claimId: { type: "string", minLength: 8, maxLength: 100 },
          },
        },
      },
    },
    async (req, reply) => {
      const player = req.accountId;
      const market = marketFor(catalog, req.body.fighterType);
      if (!market) return reply.code(400).send({ error: "UNKNOWN_FIGHTER" });
      const day = utcDay(now());
      let reserved = false;
      let r;
      try {
        r = await exchange.execute(
          {
            type: "issueUnits",
            accountId: player,
            requestKey: `claim:${req.body.claimId}`,
            market,
            quantity: 1,
            rewardRef: `scan:${player}:${req.body.claimId}`,
          },
          // runs inside the command queue, so two claims can't both take the last slot
          () => {
            if (ledger.left(player, day) <= 0) return "SCAN_LIMIT_REACHED";
            ledger.record(player, day);
            reserved = true;
            return null;
          },
        );
      } catch (err) {
        if (reserved) ledger.release(player, day);
        throw err;
      }
      if (reserved && !r.ok) ledger.release(player, day);
      if (!r.ok) return send(reply, r);
      if (r.replayed) reply.header("idempotent-replayed", "true");
      return reply.code(201).send({ seq: r.seq, market, claimsLeftToday: ledger.left(player, day) });
    },
  );

  app.get("/v1/me/claims", { preHandler: requireAuth }, async (req) => ({
    perDay: ledger.perDay,
    leftToday: ledger.left(req.accountId, utcDay(now())),
  }));

  app.get("/v1/catalog", async () => ({ version: catalog.version, gameplayVersion: catalog.gameplayVersion, types: catalog.types.length }));
}
