import type { FastifyReply } from "fastify";
import { OfferRejected } from "../../service/offers.js";
import type { Ctx } from "../context.js";

const STATUS: Record<string, number> = {
  BAD_OFFER: 400,
  UNKNOWN_FIGHTER: 400,
  SELF_OFFER: 400,
  PLAYER_NOT_FOUND: 404,
  OFFER_NOT_FOUND: 404,
  TOO_MANY_OFFERS: 429,
  OFFER_LIMIT_REACHED: 429,
  NOTE_NOT_ALLOWED: 400,
  OFFER_NOT_OPEN: 409,
  INSUFFICIENT_COINS: 409,
  INSUFFICIENT_UNITS: 409,
  COUNTERPARTY_INSUFFICIENT: 409,
  REQUEST_KEY_REUSED: 422,
};

const stake = {
  type: "object",
  required: ["coins", "fighters"],
  additionalProperties: false,
  properties: {
    coins: { type: "integer", minimum: 0 },
    fighters: { type: "object", maxProperties: 6, additionalProperties: { type: "integer", minimum: 1 } },
  },
};

function rejected(reply: FastifyReply, err: unknown) {
  if (err instanceof OfferRejected) return reply.code(STATUS[err.code] ?? 400).send({ error: err.code });
  throw err;
}

function offerId(raw: string): number | null {
  const id = Number(raw);
  return Number.isSafeInteger(id) && id > 0 ? id : null;
}

export function offerRoutes({ app, opts, requireAuth, idempotencyKey }: Ctx) {
  const offers = opts.offers;
  if (!offers) return;

  app.get("/v1/offers", { preHandler: requireAuth }, async (req) => offers.list(req.accountId));

  app.post<{ Body: { to: string; give: never; want: never; note?: string } }>(
    "/v1/offers",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["to", "give", "want"],
          additionalProperties: false,
          properties: { to: { type: "string", minLength: 1, maxLength: 64 }, give: stake, want: stake, note: { type: "string", maxLength: 140 } },
        },
      },
    },
    async (req, reply) => {
      const key = idempotencyKey(req);
      if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
      try {
        const { offer, replayed } = await offers.create(req.accountId, key, req.body);
        if (replayed) reply.header("idempotent-replayed", "true");
        return reply.code(201).send(offer);
      } catch (err) {
        return rejected(reply, err);
      }
    },
  );

  // accept / decline / cancel all look the same from the outside
  for (const action of ["accept", "decline", "cancel"] as const) {
    app.post<{ Params: { id: string } }>(`/v1/offers/:id/${action}`, { preHandler: requireAuth }, async (req, reply) => {
      const id = offerId(req.params.id);
      if (!id) return reply.code(404).send({ error: "OFFER_NOT_FOUND" });
      try {
        if (action === "accept") {
          const { offer, replayed } = await offers.accept(req.accountId, id);
          if (replayed) reply.header("idempotent-replayed", "true");
          return offer;
        }
        return action === "decline" ? await offers.decline(req.accountId, id) : await offers.cancel(req.accountId, id);
      } catch (err) {
        return rejected(reply, err);
      }
    });
  }
}
