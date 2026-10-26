import { createHash } from "node:crypto";
import type { FastifyInstance } from "fastify";

export interface RateLimitOptions {
  /** Requests per minute for a signed-in player. */
  perMinute: number;
  /** Requests per minute for an address with no token (logins, public data). */
  anonymousPerMinute: number;
  now?: () => number;
}

interface Bucket {
  tokens: number;
  at: number;
}

/**
 * Token buckets in memory, one per player (or per address when signed out). Bursts are fine;
 * a steady flood gets 429 with Retry-After. One server process, so memory is enough.
 */
export function rateLimit(app: FastifyInstance, opts: RateLimitOptions) {
  const now = opts.now ?? (() => Date.now());
  const buckets = new Map<string, Bucket>();
  let sweptAt = now();

  // Tops up a bucket, then takes one token. Returns seconds to wait if it's empty.
  function take(key: string, limit: number, t: number): number {
    const b = buckets.get(key) ?? { tokens: limit, at: t };
    b.tokens = Math.min(limit, b.tokens + ((t - b.at) / 60_000) * limit);
    b.at = t;
    buckets.set(key, b);
    if (b.tokens < 1) return Math.ceil(((1 - b.tokens) / limit) * 60);
    b.tokens -= 1;
    return 0;
  }

  // Every address also has a roomy cap of its own, so making up a new token for each
  // request doesn't buy a fresh bucket. Roomy because a household can share one address.
  const perAddress = Math.max(opts.anonymousPerMinute, opts.perMinute * 4);

  app.addHook("onRequest", async (req, reply) => {
    if (req.url === "/healthz" || req.url === "/readyz") return;
    const t = now();

    // forget idle buckets now and then so memory stays small
    if (t - sweptAt > 60_000) {
      for (const [k, b] of buckets) if (t - b.at > 120_000) buckets.delete(k);
      sweptAt = t;
    }

    const auth = req.headers.authorization;
    const wait = auth
      ? take(`ip:${req.ip}`, perAddress, t) || take(`t:${createHash("sha256").update(auth).digest("base64url").slice(0, 22)}`, opts.perMinute, t)
      : take(`anon:${req.ip}`, opts.anonymousPerMinute, t);
    if (wait) return reply.code(429).header("retry-after", String(wait)).send({ error: "RATE_LIMITED", retryAfter: wait });
  });
}
