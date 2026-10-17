import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { PGlite } from "@electric-sql/pglite";
import pg from "pg";

/** The subset of a database the service needs. Implemented for Postgres (pg) and PGlite. */
export interface Tx {
  query<T = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<{ rows: T[] }>;
}

export interface Db extends Tx {
  /** Runs fn in one transaction: all of its writes commit together or not at all. */
  transaction<R>(fn: (tx: Tx) => Promise<R>): Promise<R>;
  /** Runs a multi-statement SQL script (no parameters). */
  exec(sql: string): Promise<void>;
  close(): Promise<void>;
}

/**
 * Opens a database from a URL.
 *   postgres://user:pass@host/db  real Postgres
 *   pglite:./data                 embedded Postgres stored in a folder (no install needed)
 *   pglite:memory                 embedded, in memory (tests)
 */
export async function openDb(url: string): Promise<Db> {
  if (url.startsWith("pglite:")) {
    const where = url.slice("pglite:".length);
    return pgliteDb(where === "memory" || where === "" ? new PGlite() : new PGlite(where));
  }
  return pgDb(new pg.Pool({ connectionString: url, max: 10 }));
}

export function pgliteDb(lite: PGlite): Db {
  return {
    query: (sql, params) => lite.query(sql, params) as never,
    transaction: (fn) => lite.transaction((tx) => fn({ query: (sql, params) => tx.query(sql, params) as never })),
    exec: async (sql) => {
      await lite.exec(sql);
    },
    close: () => lite.close(),
  };
}

export function pgDb(pool: pg.Pool): Db {
  // int8 (bigint) columns come back as strings by default; our values fit in a double.
  pg.types.setTypeParser(20, (v) => Number(v));
  return {
    query: (sql, params) => pool.query(sql, params as unknown[]) as never,
    async transaction(fn) {
      const client = await pool.connect();
      try {
        await client.query("BEGIN");
        const out = await fn({ query: (sql, params) => client.query(sql, params as unknown[]) as never });
        await client.query("COMMIT");
        return out;
      } catch (err) {
        await client.query("ROLLBACK").catch(() => {});
        throw err;
      } finally {
        client.release();
      }
    },
    exec: async (sql) => {
      await pool.query(sql);
    },
    close: () => pool.end(),
  };
}

const MIGRATIONS_DIR = fileURLToPath(new URL("../../migrations/", import.meta.url));

/** Applies any migrations in server/migrations that haven't run yet, in filename order. */
export async function migrate(db: Db, dir = MIGRATIONS_DIR): Promise<string[]> {
  await db.exec(
    "CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())",
  );
  const done = new Set((await db.query<{ name: string }>("SELECT name FROM schema_migrations")).rows.map((r) => r.name));
  const files = readdirSync(dir)
    .filter((f) => f.endsWith(".sql"))
    .sort();
  const applied: string[] = [];
  for (const f of files) {
    if (done.has(f)) continue;
    try {
      await db.exec(`BEGIN;\n${readFileSync(dir + f, "utf8")}\nINSERT INTO schema_migrations (name) VALUES ('${f}');\nCOMMIT;`);
    } catch (err) {
      await db.exec("ROLLBACK").catch(() => {});
      throw new Error(`migration ${f} failed: ${(err as Error).message}`);
    }
    applied.push(f);
  }
  return applied;
}
