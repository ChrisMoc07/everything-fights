import type { Db } from "../db/db.js";

/** "2026-10-17" for a moment, in UTC. */
export function utcDay(d: Date): string {
  return d.toISOString().slice(0, 10);
}

/**
 * Counts accepted scan claims per player per UTC day, so the server, not the phone, decides how
 * many tradable units a player can claim. Rebuilt from the durable command log on startup.
 *
 * Honest limit: photos stay on the phone, so the server can't prove a scan was real. The daily
 * allowance and one-time claim ids cap how much any one account can mint.
 */
export class ClaimLedger {
  private counts = new Map<string, number>();

  constructor(readonly perDay: number) {}

  private key(player: string, day: string) {
    return `${player}\u0000${day}`;
  }

  async load(db: Db): Promise<void> {
    this.counts.clear();
    const { rows } = await db.query<{ account_id: string; day: string; n: number }>(
      `SELECT account_id, to_char(created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS day, count(*)::int AS n
       FROM command_log
       WHERE command->>'type' = 'issueUnits' AND command->>'rewardRef' LIKE 'scan:%' AND (result->>'ok')::boolean
       GROUP BY 1, 2`,
    );
    for (const r of rows) this.counts.set(this.key(r.account_id, r.day), Number(r.n));
  }

  used(player: string, day: string): number {
    return this.counts.get(this.key(player, day)) ?? 0;
  }

  left(player: string, day: string): number {
    return Math.max(0, this.perDay - this.used(player, day));
  }

  record(player: string, day: string): void {
    const k = this.key(player, day);
    this.counts.set(k, (this.counts.get(k) ?? 0) + 1);
  }

  /** Undo a record whose claim didn't go through. */
  release(player: string, day: string): void {
    const k = this.key(player, day);
    this.counts.set(k, Math.max(0, (this.counts.get(k) ?? 0) - 1));
  }
}
