import type { Ctx } from "../context.js";

export function orderRoutes({ app, exchange, requireAuth, idempotencyKey, send }: Ctx) {
  app.post<{ Body: { market: string; side: "buy" | "sell"; price: number; quantity: number } }>(
    "/v1/orders",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["market", "side", "price", "quantity"],
          additionalProperties: false,
          properties: {
            market: { type: "string" },
            side: { type: "string", enum: ["buy", "sell"] },
            price: { type: "integer" },
            quantity: { type: "integer" },
          },
        },
      },
    },
    async (req, reply) => {
      const key = idempotencyKey(req);
      if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
      const r = await exchange.execute({
        type: "placeOrder",
        accountId: req.accountId, // always from the token, never the body
        requestKey: key,
        market: req.body.market,
        side: req.body.side,
        limitPrice: req.body.price,
        quantity: req.body.quantity,
      });
      return send(reply, r, 201);
    },
  );

  app.delete<{ Params: { id: string } }>("/v1/orders/:id", { preHandler: requireAuth }, async (req, reply) => {
    const key = idempotencyKey(req);
    if (!key) return reply.code(400).send({ error: "IDEMPOTENCY_KEY_REQUIRED" });
    const r = await exchange.execute({ type: "cancelOrder", accountId: req.accountId, requestKey: key, orderId: req.params.id });
    return send(reply, r);
  });
}
