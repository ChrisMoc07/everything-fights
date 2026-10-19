import type { Db } from "../db/db.js";
import { utcDay } from "./claims.js";
import type { Exchange } from "./exchange.js";

export interface DailyStatus {
  day: string;
  claimedToday: boolean;
  /** Days in a row, counting today if it's claimed. */
  streak: number;
  /** What claiming today pays (or paid). */
  todayAmount: number;
  cycle: number[];
  /** Position of today in the 7-day cycle, 0-based. */
  cycleIndex: number;
  nextResetAt: string;
}

const DAY_MS = 86_400_000;

/**
 * Free coins once per UTC day. The amount climbs with your streak and loops every week.
 * Each payout is an ordinary coin issuance with a one-time reward ref, so it's in the ledger
 * like everything else and can't be paid twice.
 */
export class DailyRewards {
  private claimed = new Map<string, Set<string>>();

  constructor(
    private readonly exchange: Exchange,
    readonly cycle: number[],
  ) {
    if (cycle.length === 0 || cycle.some((n) => !Number.isInteger(n) || n < 1)) throw new Error("bad daily reward cycle");
  }

  async load(db: Db): Promise<void> {
    this.claimed.clear();
    const { rows } = await db.query<{ ref: string }>(
      `SELECT command->>'rewardRef' AS ref FROM command_log
        WHERE command->>'type' = 'issueCoins' AND command->>'rewardRef' LIKE 'daily:%' AND (result->>'ok')::boolean`,
    );
    for (const { ref } of rows) {
      const [, player, day] = ref.split(":");
      if (player && day) this.mark(player, day);
    }
  }

  private mark(player: string, day: string) {
    let s = this.claimed.get(player);
    if (!s) this.claimed.set(player, (s = new Set()));
    s.add(day);
  }

  private has(player: string, day: string) {
    return this.claimed.get(player)?.has(day) ?? false;
  }

  /** Consecutive claimed days ending on `day`. */
  private streakEnding(player: string, day: string): number {
    let n = 0;
    let t = Date.parse(`${day}T00:00:00Z`);
    while (this.has(player, utcDay(new Date(t)))) {
      n++;
      t -= DAY_MS;
    }
    return n;
  }

  status(player: string, now: Date): DailyStatus {
    const today = utcDay(now);
    const yesterday = utcDay(new Date(now.getTime() - DAY_MS));
    const claimedToday = this.has(player, today);
    const before = this.streakEnding(player, yesterday);
    const index = before % this.cycle.length;
    return {
      day: today,
      claimedToday,
      streak: claimedToday ? before + 1 : before,
      todayAmount: this.cycle[index]!,
      cycle: this.cycle,
      cycleIndex: index,
      nextResetAt: new Date(Date.parse(`${today}T00:00:00Z`) + DAY_MS).toISOString(),
    };
  }

  async claim(player: string, now: Date): Promise<{ status: DailyStatus; replayed: boolean }> {
    const s = this.status(player, now);
    const r = await this.exchange.execute({
      type: "issueCoins",
      accountId: player,
      requestKey: `daily:${s.day}`,
      amount: s.todayAmount,
      rewardRef: `daily:${player}:${s.day}`,
    });
    if (!r.ok) throw new Error(`daily reward refused: ${r.code}`);
    this.mark(player, s.day);
    return { status: this.status(player, now), replayed: Boolean(r.replayed) || s.claimedToday };
  }
}
