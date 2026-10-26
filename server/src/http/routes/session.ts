import { AppleRejected } from "../../service/apple.js";
import { createSession, isValidPlayerId, linkApple, nameTaken, playerForApple, revokeSession } from "../../service/auth.js";
import type { Ctx } from "../context.js";

export function sessionRoutes({ app, opts, db, exchange }: Ctx) {
  const taken = (name: string) => nameTaken(db, (id) => exchange.state.accounts.has(id), name);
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

  // Is this name free? For the name picker on first sign-in.
  app.get<{ Params: { name: string } }>("/v1/names/:name", async (req) => {
    const name = req.params.name;
    if (!isValidPlayerId(name)) return { name, available: false, reason: "INVALID_PLAYER_ID" };
    return { name, available: !(await taken(name)) };
  });

  const apple = opts.apple;
  if (apple) {
    // First time: send a playerId to claim a name. After that the Apple account alone signs you in.
    app.post<{ Body: { identityToken: string; nonce?: string; playerId?: string } }>(
      "/v1/auth/apple",
      {
        schema: {
          body: {
            type: "object",
            required: ["identityToken"],
            additionalProperties: false,
            properties: {
              identityToken: { type: "string", minLength: 10, maxLength: 4096 },
              nonce: { type: "string", minLength: 8, maxLength: 128 },
              playerId: { type: "string", maxLength: 64 },
            },
          },
        },
      },
      async (req, reply) => {
        let sub: string;
        try {
          sub = (await apple.verify(req.body.identityToken, req.body.nonce)).sub;
        } catch (err) {
          if (err instanceof AppleRejected) {
            return reply.code(err.code === "KEYS_UNAVAILABLE" ? 503 : 401).send({ error: err.code });
          }
          throw err;
        }
        let playerId = await playerForApple(db, sub);
        let created = false;
        if (!playerId) {
          const wanted = req.body.playerId;
          if (!wanted) return reply.code(409).send({ error: "NEEDS_PLAYER_ID" });
          if (!isValidPlayerId(wanted)) return reply.code(400).send({ error: "INVALID_PLAYER_ID" });
          if ((await taken(wanted)) || !(await linkApple(db, sub, wanted))) return reply.code(409).send({ error: "NAME_TAKEN" });
          playerId = wanted;
          created = true;
        }
        await grantStarter(playerId);
        const s = await createSession(db, playerId);
        return { token: s.token, expiresAt: s.expiresAt.toISOString(), playerId, created };
      },
    );
  }

  app.post("/v1/logout", async (req, reply) => {
    await revokeSession(db, req.headers.authorization);
    return reply.code(204).send();
  });
}
