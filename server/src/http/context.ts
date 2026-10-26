import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import type { Catalog } from "../catalog.js";
import type { Db } from "../db/db.js";
import type { CommandResult, RejectCode } from "../engine/index.js";
import { authenticate } from "../service/auth.js";
import type { Arena } from "../service/arena.js";
import type { ClaimLedger } from "../service/claims.js";
import type { AppleVerifier } from "../service/apple.js";
import type { Offers } from "../service/offers.js";
import type { Notifier } from "../push/notifier.js";
import type { Safety } from "../service/safety.js";
import type { DailyRewards } from "../service/rewards.js";
import type { Seasons } from "../service/seasons.js";
import type { CollectionSets } from "../service/sets.js";
import type { Exchange } from "../service/exchange.js";

export interface AppOptions {
  db: Db;
  exchange: Exchange;
  /** Turns on POST /v1/dev/login. Local testing only. */
  devLogin?: boolean;
  /** Turns on /v1/admin/*. */
  adminKey?: string;
  starterCoins?: number;
  catalog?: Catalog;
  claims?: ClaimLedger;
  arena?: Arena;
  rewards?: DailyRewards;
  offers?: Offers;
  seasons?: Seasons;
  sets?: CollectionSets;
  safety?: Safety;
  notifier?: Notifier;
  /** Per-minute request limits. Off when not set. */
  rateLimit?: { perMinute: number; anonymousPerMinute: number; now?: () => number };
  /** Turns on POST /v1/auth/apple. */
  apple?: AppleVerifier;
  /** Trust X-Forwarded-For from a load balancer in front of us. */
  trustProxy?: boolean;
  /** Injectable clock for tests. */
  now?: () => Date;
  logger?: boolean;
}

declare module "fastify" {
  interface FastifyRequest {
    accountId: string;
  }
}

const STATUS: Partial<Record<RejectCode, number>> = {
  ACCOUNT_NOT_FOUND: 404,
  ORDER_NOT_FOUND: 404,
  INSUFFICIENT_COINS: 409,
  INSUFFICIENT_UNITS: 409,
  SELF_TRADE: 409,
  ORDER_NOT_OPEN: 409,
  DUPLICATE_REWARD: 409,
  REQUEST_KEY_REUSED: 422,
};

const EXTRA_STATUS: Record<string, number> = { SCAN_LIMIT_REACHED: 429, UNKNOWN_FIGHTER: 400 };

/** Shared bits every route file needs. */
export interface Ctx {
  app: FastifyInstance;
  opts: AppOptions;
  db: Db;
  exchange: Exchange;
  now: () => Date;
  requireAuth: (req: FastifyRequest, reply: FastifyReply) => Promise<unknown>;
  idempotencyKey: (req: FastifyRequest) => string | null;
  send: (reply: FastifyReply, r: CommandResult, okStatus?: number) => FastifyReply;
}

export function makeCtx(app: FastifyInstance, opts: AppOptions): Ctx {
  const { db } = opts;
  return {
    app,
    opts,
    db,
    exchange: opts.exchange,
    now: opts.now ?? (() => new Date()),

    requireAuth: async (req, reply) => {
      const id = await authenticate(db, req.headers.authorization);
      if (!id) return reply.code(401).send({ error: "UNAUTHORIZED" });
      req.accountId = id;
    },

    idempotencyKey: (req) => {
      const k = req.headers["idempotency-key"];
      return typeof k === "string" && k.length >= 1 && k.length <= 128 ? k : null;
    },

    send: (reply, r, okStatus = 200) => {
      if (r.replayed) reply.header("idempotent-replayed", "true");
      if (r.ok) {
        const { ok: _ok, replayed: _r, ...body } = r;
        return reply.code(okStatus).send(body);
      }
      return reply.code(STATUS[r.code] ?? EXTRA_STATUS[r.code] ?? 400).send({ error: r.code });
    },
  };
}

/** Clamp a query-string number into a range, with a default. */
export function clampInt(raw: unknown, def: number, min: number, max: number): number {
  return Math.min(Math.max(Math.trunc(Number(raw)) || def, min), max);
}
