import { createHash, randomBytes } from "node:crypto";
import type { Db } from "../db/db.js";

const SESSION_DAYS = 30;
const ACCOUNT_RE = /^[a-zA-Z0-9_-]{3,64}$/;

export function isValidPlayerId(id: unknown): id is string {
  return typeof id === "string" && ACCOUNT_RE.test(id) && !id.startsWith("SYSTEM_");
}

function hash(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

/** Creates a session for an already-verified account and returns the bearer token (shown once). */
export async function createSession(db: Db, accountId: string): Promise<{ token: string; expiresAt: Date }> {
  const token = randomBytes(32).toString("base64url");
  const expiresAt = new Date(Date.now() + SESSION_DAYS * 86_400_000);
  await db.query("INSERT INTO sessions (token_hash, account_id, expires_at) VALUES ($1, $2, $3)", [
    hash(token),
    accountId,
    expiresAt.toISOString(),
  ]);
  return { token, expiresAt };
}

/** Returns the account for a bearer token, or null if missing, unknown or expired. */
export async function authenticate(db: Db, authorization: string | undefined): Promise<string | null> {
  if (!authorization?.startsWith("Bearer ")) return null;
  const token = authorization.slice(7).trim();
  if (token.length < 20 || token.length > 100) return null;
  const { rows } = await db.query<{ account_id: string }>(
    "SELECT account_id FROM sessions WHERE token_hash = $1 AND expires_at > now()",
    [hash(token)],
  );
  return rows[0]?.account_id ?? null;
}

export async function revokeSession(db: Db, authorization: string | undefined): Promise<void> {
  if (!authorization?.startsWith("Bearer ")) return;
  await db.query("DELETE FROM sessions WHERE token_hash = $1", [hash(authorization.slice(7).trim())]);
}
