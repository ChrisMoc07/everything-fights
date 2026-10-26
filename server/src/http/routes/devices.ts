import type { Ctx } from "../context.js";

// Phones register their push token here after the player allows notifications.
export function deviceRoutes({ app, opts, requireAuth }: Ctx) {
  const notifier = opts.notifier;
  if (!notifier) return;

  app.put<{ Body: { token: string; sandbox?: boolean } }>(
    "/v1/devices",
    {
      preHandler: requireAuth,
      schema: {
        body: {
          type: "object",
          required: ["token"],
          additionalProperties: false,
          properties: { token: { type: "string", pattern: "^[0-9a-fA-F]{32,200}$" }, sandbox: { type: "boolean" } },
        },
      },
    },
    async (req, reply) => {
      await notifier.registerDevice(req.accountId, req.body.token.toLowerCase(), req.body.sandbox ?? false);
      return reply.code(204).send();
    },
  );

  app.delete<{ Params: { token: string } }>("/v1/devices/:token", { preHandler: requireAuth }, async (req, reply) => {
    await notifier.forgetDevice(req.accountId, req.params.token.toLowerCase());
    return reply.code(204).send();
  });
}
