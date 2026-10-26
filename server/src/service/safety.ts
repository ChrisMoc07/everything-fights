import type { Db } from "../db/db.js";

export type ReportReason = "scam" | "offensive" | "cheating" | "other";

export class SafetyRejected extends Error {
  constructor(readonly code: "SELF" | "PLAYER_NOT_FOUND" | "TOO_MANY_REPORTS") {
    super(code);
  }
}

/** Blocks and reports. A block hides you from someone: they can't send you offers. */
export class Safety {
  constructor(
    private readonly db: Db,
    private readonly playerExists: (id: string) => boolean,
    private readonly reportsPerDay = 10,
    private readonly now: () => Date = () => new Date(),
  ) {}

  async block(me: string, them: string) {
    if (me === them) throw new SafetyRejected("SELF");
    if (!this.playerExists(them)) throw new SafetyRejected("PLAYER_NOT_FOUND");
    await this.db.query("INSERT INTO player_blocks (blocker, blocked) VALUES ($1, $2) ON CONFLICT DO NOTHING", [me, them]);
  }

  async unblock(me: string, them: string) {
    await this.db.query("DELETE FROM player_blocks WHERE blocker = $1 AND blocked = $2", [me, them]);
  }

  async blocked(me: string): Promise<string[]> {
    const { rows } = await this.db.query<{ blocked: string }>("SELECT blocked FROM player_blocks WHERE blocker = $1 ORDER BY blocked", [me]);
    return rows.map((r) => r.blocked);
  }

  /** Has either of them blocked the other? */
  async between(a: string, b: string): Promise<boolean> {
    const { rows } = await this.db.query(
      "SELECT 1 FROM player_blocks WHERE (blocker = $1 AND blocked = $2) OR (blocker = $2 AND blocked = $1) LIMIT 1",
      [a, b],
    );
    return rows.length > 0;
  }

  async report(me: string, them: string, reason: ReportReason, detail = "", offerId?: number) {
    if (me === them) throw new SafetyRejected("SELF");
    if (!this.playerExists(them)) throw new SafetyRejected("PLAYER_NOT_FOUND");
    const since = new Date(this.now().getTime() - 86_400_000);
    const { rows } = await this.db.query<{ n: number }>(
      "SELECT count(*)::int AS n FROM reports WHERE reporter = $1 AND created_at > $2",
      [me, since],
    );
    if (Number(rows[0]?.n ?? 0) >= this.reportsPerDay) throw new SafetyRejected("TOO_MANY_REPORTS");
    const ins = await this.db.query<{ id: number }>(
      "INSERT INTO reports (reporter, reported, reason, offer_id, detail, created_at) VALUES ($1, $2, $3, $4, $5, $6) RETURNING id",
      [me, them, reason, offerId ?? null, detail.slice(0, 500), this.now()],
    );
    return { id: Number(ins.rows[0]!.id) };
  }

  /** For moderators: who's been reported most lately. */
  async summary(limit = 50) {
    const { rows } = await this.db.query<{ reported: string; n: number; reasons: string[]; last: unknown }>(
      `SELECT reported, count(*)::int AS n, array_agg(DISTINCT reason) AS reasons, max(created_at) AS last
         FROM reports GROUP BY reported ORDER BY n DESC, last DESC LIMIT $1`,
      [limit],
    );
    return rows.map((r) => ({ player: r.reported, reports: Number(r.n), reasons: r.reasons, last: new Date(r.last as string).toISOString() }));
  }
}
