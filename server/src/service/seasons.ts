import type { Db } from "../db/db.js";
import { type League, leagueFor } from "./arena.js";
import type { Exchange } from "./exchange.js";

export interface SeasonConfig {
  /** When season 1 starts (a Monday, UTC). */
  epoch: string;
  days: number;
  /** Arena fights you need in a season to earn its reward. */
  minFights: number;
  /** Coins by league id, for where you finished. */
  rewards: Record<string, number>;
}

export interface SeasonWindow {
  number: number;
  startsAt: string;
  endsAt: string;
}

export interface SeasonResult extends SeasonWindow {
  rating: number;
  league: string;
  fights: number;
  reward: number;
  eligible: boolean;
  claimed: boolean;
}

export class SeasonRejected extends Error {
  constructor(readonly code: "NO_SEASON" | "NOT_ELIGIBLE") {
    super(code);
  }
}

const DAY_MS = 86_400_000;

/**
 * Weekly arena seasons. Ratings carry over; a season is just a window of time.
 * When one ends, everyone who played enough can claim coins for the league they finished in.
 * The finish is read back from battle history, so nothing needs to run at midnight.
 */
export class Seasons {
  private readonly epoch: number;

  constructor(
    private readonly db: Db,
    private readonly exchange: Exchange,
    readonly config: SeasonConfig,
    private readonly leagues: League[],
    private readonly startRating: number,
    private readonly now: () => Date = () => new Date(),
  ) {
    this.epoch = Date.parse(config.epoch);
    if (!Number.isFinite(this.epoch) || !(config.days >= 1)) throw new Error("bad season config");
  }

  /** Season number at a moment. 0 means before the first season. */
  numberAt(at: Date): number {
    const t = at.getTime() - this.epoch;
    return t < 0 ? 0 : Math.floor(t / (this.config.days * DAY_MS)) + 1;
  }

  window(n: number): SeasonWindow {
    const start = this.epoch + (n - 1) * this.config.days * DAY_MS;
    return { number: n, startsAt: new Date(start).toISOString(), endsAt: new Date(start + this.config.days * DAY_MS).toISOString() };
  }

  private static ref(player: string, n: number) {
    return `season:${player}:${n}`;
  }

  /** Where a player stood when season n ended. */
  async result(player: string, n: number): Promise<SeasonResult> {
    const w = this.window(n);
    const last = await this.db.query<{ rating: number }>(
      `SELECT CASE WHEN attacker = $1 THEN attacker_after ELSE defender_after END AS rating
         FROM arena_battles WHERE (attacker = $1 OR defender = $1) AND created_at < $2
        ORDER BY created_at DESC, id DESC LIMIT 1`,
      [player, w.endsAt],
    );
    const fought = await this.db.query<{ n: number }>(
      "SELECT count(*)::int AS n FROM arena_battles WHERE attacker = $1 AND created_at >= $2 AND created_at < $3",
      [player, w.startsAt, w.endsAt],
    );
    const claimed = await this.db.query("SELECT 1 FROM issuance_events WHERE reward_ref = $1", [Seasons.ref(player, n)]);
    const rating = Number(last.rows[0]?.rating ?? this.startRating);
    const league = leagueFor(rating, this.leagues).id;
    const fights = Number(fought.rows[0]?.n ?? 0);
    return {
      ...w,
      rating,
      league,
      fights,
      reward: this.config.rewards[league] ?? 0,
      eligible: fights >= this.config.minFights,
      claimed: claimed.rows.length > 0,
    };
  }

  async status(player: string) {
    const n = this.numberAt(this.now());
    const current = n > 0 ? await this.result(player, n) : null;
    const last = n > 1 ? await this.result(player, n - 1) : null;
    return {
      current: current && { ...current, claimed: false },
      last,
      minFights: this.config.minFights,
      rewards: this.config.rewards,
    };
  }

  /** Claim last season's reward. A second call pays nothing more. */
  async claim(player: string): Promise<{ result: SeasonResult; replayed: boolean }> {
    const n = this.numberAt(this.now()) - 1;
    if (n < 1) throw new SeasonRejected("NO_SEASON");
    const r = await this.result(player, n);
    if (!r.eligible || r.reward < 1) throw new SeasonRejected("NOT_ELIGIBLE");
    const res = await this.exchange.execute({
      type: "issueCoins",
      accountId: player,
      requestKey: Seasons.ref(player, n),
      amount: r.reward,
      rewardRef: Seasons.ref(player, n),
    });
    if (!res.ok && res.code !== "DUPLICATE_REWARD") throw new Error(`season reward refused: ${res.code}`);
    return { result: { ...r, claimed: true }, replayed: r.claimed || !res.ok || Boolean(res.replayed) };
  }
}
