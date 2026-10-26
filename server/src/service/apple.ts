import { createHash, createPublicKey, verify } from "node:crypto";

/** One key from Apple's JWKS (https://appleid.apple.com/auth/keys). */
export interface Jwk {
  kty: string;
  kid: string;
  use?: string;
  alg?: string;
  n: string;
  e: string;
}

export type AppleError = "BAD_TOKEN" | "BAD_SIGNATURE" | "WRONG_ISSUER" | "WRONG_AUDIENCE" | "EXPIRED" | "BAD_NONCE" | "KEYS_UNAVAILABLE";

export class AppleRejected extends Error {
  constructor(readonly code: AppleError) {
    super(code);
  }
}

export interface AppleIdentity {
  sub: string;
  email?: string;
}

const ISSUER = "https://appleid.apple.com";
const KEYS_URL = "https://appleid.apple.com/auth/keys";
const KEY_CACHE_MS = 6 * 3_600_000;
/** An unknown key id refetches at most this often, so junk tokens can't hammer Apple. */
const REFETCH_GAP_MS = 60_000;

const b64json = (part: string) => JSON.parse(Buffer.from(part, "base64url").toString("utf8")) as Record<string, unknown>;

/**
 * Checks an identity token from Sign in with Apple: RS256 signature against Apple's
 * published keys, issuer, audience (our bundle id), expiry, and the nonce if we sent one.
 */
export class AppleVerifier {
  private keys: Jwk[] = [];
  private fetchedAt = 0;

  constructor(
    /** The app's bundle id. Tokens for any other app are refused. */
    private readonly audience: string,
    private readonly fetchKeys: () => Promise<Jwk[]> = defaultFetch,
    private readonly now: () => Date = () => new Date(),
  ) {}

  private async key(kid: string, retry = true): Promise<Jwk> {
    const age = Date.now() - this.fetchedAt;
    const unknown = !this.keys.some((k) => k.kid === kid);
    if (age > KEY_CACHE_MS || (unknown && age > REFETCH_GAP_MS)) {
      try {
        this.keys = await this.fetchKeys();
        this.fetchedAt = Date.now();
      } catch {
        if (!this.keys.length) throw new AppleRejected("KEYS_UNAVAILABLE");
      }
    }
    const k = this.keys.find((x) => x.kid === kid);
    if (k) return k;
    if (retry && Date.now() - this.fetchedAt > REFETCH_GAP_MS) return this.key(kid, false);
    throw new AppleRejected("BAD_SIGNATURE");
  }

  async verify(token: string, rawNonce?: string): Promise<AppleIdentity> {
    const parts = typeof token === "string" ? token.split(".") : [];
    if (parts.length !== 3) throw new AppleRejected("BAD_TOKEN");
    let header: Record<string, unknown>, claims: Record<string, unknown>;
    try {
      header = b64json(parts[0]!);
      claims = b64json(parts[1]!);
    } catch {
      throw new AppleRejected("BAD_TOKEN");
    }
    if (header.alg !== "RS256" || typeof header.kid !== "string") throw new AppleRejected("BAD_TOKEN");

    const jwk = await this.key(header.kid);
    const pub = createPublicKey({ key: { kty: jwk.kty, n: jwk.n, e: jwk.e }, format: "jwk" });
    const ok = verify("RSA-SHA256", Buffer.from(`${parts[0]}.${parts[1]}`), pub, Buffer.from(parts[2]!, "base64url"));
    if (!ok) throw new AppleRejected("BAD_SIGNATURE");

    if (claims.iss !== ISSUER) throw new AppleRejected("WRONG_ISSUER");
    const aud = claims.aud;
    if (aud !== this.audience && !(Array.isArray(aud) && aud.includes(this.audience))) throw new AppleRejected("WRONG_AUDIENCE");
    if (typeof claims.exp !== "number" || claims.exp * 1000 <= this.now().getTime()) throw new AppleRejected("EXPIRED");
    if (rawNonce !== undefined) {
      // the app hashes its nonce before handing it to Apple, so the token carries the hash
      const want = createHash("sha256").update(rawNonce).digest("hex");
      if (claims.nonce !== want) throw new AppleRejected("BAD_NONCE");
    }
    if (typeof claims.sub !== "string" || !claims.sub) throw new AppleRejected("BAD_TOKEN");
    return { sub: claims.sub, email: typeof claims.email === "string" ? claims.email : undefined };
  }
}

async function defaultFetch(): Promise<Jwk[]> {
  const r = await fetch(KEYS_URL);
  if (!r.ok) throw new Error(`apple keys: HTTP ${r.status}`);
  return ((await r.json()) as { keys: Jwk[] }).keys;
}
