import { randomBytes } from "node:crypto";
import type { Db, Tx } from "../db/db.js";
import type { Catalog } from "../catalog.js";
import { marketFor } from "../catalog.js";
import { type BattleCatalog, BattleEngine, eventsHash, swiftRound } from "../game/battle.js";
import { utcDay } from "./claims.js";

export interface League {
  id: string;
  name: string;
  min: number;
  color: string;
}

export interface ArenaConfig {
  startRating: number;
  kFactor: number;
  minRating: number;
  fightsPerDay: number;
  leagues: League[];
  season?: import("./seasons.js").SeasonConfig;
}

export type ArenaError =
  | "BAD_TEAM"
  | "UNKNOWN_FIGHTER"
  | "NOT_OWNED"
  | "NO_DEFENSE"
  | "OPPONENT_NOT_FOUND"
  | "OPPONENT_UNAVAILABLE"
  | "SELF_FIGHT"
  | "ARENA_LIMIT_REACHED"
  | "REQUEST_KEY_REUSED";

export class ArenaRejected extends Error {
  constructor(readonly code: ArenaError) {
    super(code);
  }
}

/** Plain Elo. Zero-sum: whatever the attacker gains, the defender loses. */
export function eloDelta(attacker: number, defender: number, score: 0 | 0.5 | 1, k: number): number {
  const expected = 1 / (1 + 10 ** ((defender - attacker) / 400));
  return swiftRound(k * (score - expected));
}

export function leagueFor(rating: number, leagues: League[]): League {
  let out = leagues[0]!;
  for (const l of leagues) if (rating >= l.min) out = l;
  return out;
}

export interface FightOutcome {
  battleId: number;
  opponent: string;
  seed: string;
  attackerTeam: string[];
  defenderTeam: string[];
  result: "win" | "loss" | "draw";
  rounds: number;
  eventsHash: string;
  rating: { before: number; after: number; delta: number };
  opponentRating: { before: number; after: number };
  fightsLeftToday: number;
}

interface PlayerRow {
  player_id: string;
  rating: number;
  wins: number;
  losses: number;
  draws: number;
  defense: string[];
}

interface BattleRow {
  id: number;
  attacker: string;
  request_key: string;
  defender: string;
  attacker_team: string[];
  defender_team: string[];
  seed: string;
  winner: "attacker" | "defender" | null;
  rounds: number;
  events_hash: string;
  attacker_before: number;
  attacker_after: number;
  defender_before: number;
  defender_after: number;
  created_at: Date | string;
}

/**
 * Async PvP. We pick every seed (so nobody can shop for a lucky one), run the fight with the
 * same engine the phones use, and move both ratings in one transaction. The phone replays
 * the fight from the seed and checks the fingerprint.
 */
export class Arena {
  readonly config: ArenaConfig;
  private readonly engine: BattleEngine;
  private queue: Promise<unknown> = Promise.resolve();
  /** Called after each new fight (not replays), e.g. to tell the defender. */
  onFight?: (o: FightOutcome & { attacker: string }) => Promise<void> | void;

  constructor(
    private readonly db: Db,
    private readonly catalog: Catalog,
    /** Units of a market a player owns right now (from the exchange). */
    private readonly owned: (player: string, market: string) => number,
    private readonly now: () => Date = () => new Date(),
    private readonly randomSeed: () => bigint = () => randomBytes(8).readBigUInt64BE(),
  ) {
    const c = catalog as Catalog & { arena?: ArenaConfig };
    if (!c.arena) throw new Error("catalog has no arena config");
    this.config = c.arena;
    this.engine = new BattleEngine(catalog as BattleCatalog);
  }

  /** One arena write at a time, so daily limits and ratings can't race. */
  private serial<T>(fn: () => Promise<T>): Promise<T> {
    const run = this.queue.then(fn, fn);
    this.queue = run.catch(() => {});
    return run;
  }

  league(rating: number): League {
    return leagueFor(rating, this.config.leagues);
  }

  /** Checks a team: 1-3 known fighters, and the player owns enough units of each. */
  private checkTeam(player: string, team: string[]): ArenaError | null {
    if (!Array.isArray(team) || team.length < 1 || team.length > 3) return "BAD_TEAM";
    const need = new Map<string, number>();
    for (const id of team) {
      if (!marketFor(this.catalog, id)) return "UNKNOWN_FIGHTER";
      need.set(id, (need.get(id) ?? 0) + 1);
    }
    for (const [id, n] of need) if (this.owned(player, marketFor(this.catalog, id)!) < n) return "NOT_OWNED";
    return null;
  }

  private async row(q: Tx, player: string, lock = false): Promise<PlayerRow | null> {
    const { rows } = await q.query<PlayerRow>(
      `SELECT player_id, rating, wins, losses, draws, defense FROM arena_players WHERE player_id = $1${lock ? " FOR UPDATE" : ""}`,
      [player],
    );
    return rows[0] ?? null;
  }

  async setDefense(player: string, team: string[]) {
    const bad = this.checkTeam(player, team);
    if (bad) throw new ArenaRejected(bad);
    return this.serial(async () => {
      await this.db.query(
        `INSERT INTO arena_players (player_id, rating, defense, updated_at) VALUES ($1, $2, $3, $4)
         ON CONFLICT (player_id) DO UPDATE SET defense = EXCLUDED.defense, updated_at = EXCLUDED.updated_at`,
        [player, this.config.startRating, team, this.now()],
      );
      return this.profile(player);
    });
  }

  async fightsToday(q: Tx, player: string): Promise<number> {
    const day = utcDay(this.now());
    const { rows } = await q.query<{ n: number }>(
      `SELECT count(*)::int AS n FROM arena_battles
        WHERE attacker = $1 AND created_at >= $2::date AND created_at < $2::date + 1`,
      [player, day],
    );
    return Number(rows[0]?.n ?? 0);
  }

  /** Opponents near the player's rating whose defense team is still valid. */
  async opponents(player: string, n = 5) {
    const me = await this.row(this.db, player);
    const rating = me?.rating ?? this.config.startRating;
    const { rows } = await this.db.query<PlayerRow>(
      `SELECT player_id, rating, wins, losses, draws, defense FROM arena_players
        WHERE player_id <> $1 ORDER BY abs(rating - $2), player_id LIMIT $3`,
      [player, rating, n * 4],
    );
    return rows
      .filter((r) => this.checkTeam(r.player_id, r.defense) === null)
      .slice(0, n)
      .map((r) => ({
        playerId: r.player_id,
        rating: r.rating,
        league: this.league(r.rating).id,
        team: r.defense,
        wins: r.wins,
        losses: r.losses,
        // what a fight would do to the caller's rating
        onWin: eloDelta(rating, r.rating, 1, this.config.kFactor),
        onLoss: eloDelta(rating, r.rating, 0, this.config.kFactor),
      }));
  }

  async fight(attacker: string, opponent: string, team: string[], requestKey: string): Promise<{ outcome: FightOutcome; replayed: boolean }> {
    const r = await this.runFight(attacker, opponent, team, requestKey);
    if (!r.replayed) await this.onFight?.({ ...r.outcome, attacker });
    return r;
  }

  private runFight(attacker: string, opponent: string, team: string[], requestKey: string): Promise<{ outcome: FightOutcome; replayed: boolean }> {
    return this.serial(() =>
      this.db.transaction(async (tx) => {
        const prior = await tx.query<BattleRow>("SELECT * FROM arena_battles WHERE attacker = $1 AND request_key = $2", [attacker, requestKey]);
        if (prior.rows[0]) {
          const p = prior.rows[0];
          if (p.defender !== opponent || p.attacker_team.join(",") !== team.join(",")) throw new ArenaRejected("REQUEST_KEY_REUSED");
          return { outcome: this.outcomeOf(p, attacker, this.config.fightsPerDay - (await this.fightsToday(tx, attacker))), replayed: true };
        }
        if (attacker === opponent) throw new ArenaRejected("SELF_FIGHT");
        const bad = this.checkTeam(attacker, team);
        if (bad) throw new ArenaRejected(bad);
        if ((await this.fightsToday(tx, attacker)) >= this.config.fightsPerDay) throw new ArenaRejected("ARENA_LIMIT_REACHED");

        // lock both rows in a fixed order so two fights can never deadlock
        const [first, second] = attacker < opponent ? [attacker, opponent] : [opponent, attacker];
        const rowA0 = await this.row(tx, first, true);
        const rowB0 = await this.row(tx, second, true);
        const def = first === opponent ? rowA0 : rowB0;
        let att = first === attacker ? rowA0 : rowB0;
        if (!def) throw new ArenaRejected("OPPONENT_NOT_FOUND");
        if (this.checkTeam(opponent, def.defense)) throw new ArenaRejected("OPPONENT_UNAVAILABLE");
        if (!att) {
          // first fight: the attacking team becomes the player's defense too
          await tx.query("INSERT INTO arena_players (player_id, rating, defense, updated_at) VALUES ($1, $2, $3, $4)", [
            attacker,
            this.config.startRating,
            team,
            this.now(),
          ]);
          att = { player_id: attacker, rating: this.config.startRating, wins: 0, losses: 0, draws: 0, defense: team };
        }

        const seed = this.randomSeed();
        const r = this.engine.fight(team, def.defense, seed);
        const score: 0 | 0.5 | 1 = r.winner === "left" ? 1 : r.winner === "right" ? 0 : 0.5;
        const { kFactor, minRating } = this.config;
        const delta = eloDelta(att.rating, def.rating, score, kFactor);
        const attAfter = Math.max(minRating, att.rating + delta);
        const defAfter = Math.max(minRating, def.rating - delta);
        const winner = r.winner === "left" ? "attacker" : r.winner === "right" ? "defender" : null;

        const col = score === 1 ? "wins" : score === 0 ? "losses" : "draws";
        const defCol = score === 1 ? "losses" : score === 0 ? "wins" : "draws";
        await tx.query(`UPDATE arena_players SET rating = $2, ${col} = ${col} + 1 WHERE player_id = $1`, [attacker, attAfter]);
        await tx.query(`UPDATE arena_players SET rating = $2, ${defCol} = ${defCol} + 1 WHERE player_id = $1`, [opponent, defAfter]);
        const ins = await tx.query<BattleRow>(
          `INSERT INTO arena_battles (attacker, request_key, defender, attacker_team, defender_team, seed, winner, rounds,
             events_hash, attacker_before, attacker_after, defender_before, defender_after, created_at)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14) RETURNING *`,
          [attacker, requestKey, opponent, team, def.defense, seed.toString(), winner, r.rounds, eventsHash(r.events),
            att.rating, attAfter, def.rating, defAfter, this.now()],
        );
        const left = this.config.fightsPerDay - (await this.fightsToday(tx, attacker));
        return { outcome: this.outcomeOf(ins.rows[0]!, attacker, left), replayed: false };
      }),
    );
  }

  private outcomeOf(b: BattleRow, viewer: string, fightsLeft: number): FightOutcome {
    const asAttacker = b.attacker === viewer;
    const won = b.winner === null ? "draw" : (b.winner === "attacker") === asAttacker ? "win" : "loss";
    const before = asAttacker ? b.attacker_before : b.defender_before;
    const after = asAttacker ? b.attacker_after : b.defender_after;
    return {
      battleId: Number(b.id),
      opponent: asAttacker ? b.defender : b.attacker,
      seed: b.seed,
      attackerTeam: b.attacker_team,
      defenderTeam: b.defender_team,
      result: won,
      rounds: b.rounds,
      eventsHash: b.events_hash,
      rating: { before, after, delta: after - before },
      opponentRating: asAttacker ? { before: b.defender_before, after: b.defender_after } : { before: b.attacker_before, after: b.attacker_after },
      fightsLeftToday: Math.max(0, fightsLeft),
    };
  }

  /** A battle either participant can replay. */
  async battle(viewer: string, id: number) {
    const { rows } = await this.db.query<BattleRow>("SELECT * FROM arena_battles WHERE id = $1", [id]);
    const b = rows[0];
    if (!b || (b.attacker !== viewer && b.defender !== viewer)) return null;
    return {
      ...this.outcomeOf(b, viewer, 0),
      role: b.attacker === viewer ? "attack" : "defense",
      attacker: b.attacker,
      defender: b.defender,
      at: new Date(b.created_at).toISOString(),
    };
  }

  async profile(player: string) {
    const me = await this.row(this.db, player);
    const rating = me?.rating ?? this.config.startRating;
    const higher = await this.db.query<{ n: number }>("SELECT count(*)::int AS n FROM arena_players WHERE rating > $1", [rating]);
    const recent = await this.db.query<BattleRow>(
      `SELECT * FROM arena_battles WHERE attacker = $1 OR defender = $1 ORDER BY id DESC LIMIT 20`,
      [player],
    );
    return {
      playerId: player,
      rating,
      league: this.league(rating).id,
      rank: me ? Number(higher.rows[0]?.n ?? 0) + 1 : null,
      wins: me?.wins ?? 0,
      losses: me?.losses ?? 0,
      draws: me?.draws ?? 0,
      defense: me?.defense ?? [],
      defenseValid: me ? this.checkTeam(player, me.defense) === null : false,
      fightsLeftToday: Math.max(0, this.config.fightsPerDay - (await this.fightsToday(this.db, player))),
      recent: recent.rows.map((b) => ({
        ...this.outcomeOf(b, player, 0),
        role: b.attacker === player ? "attack" : "defense",
        at: new Date(b.created_at).toISOString(),
      })),
    };
  }

  /** Rating and record only, for someone else's profile. Null if they've never played. */
  async summary(player: string) {
    const r = await this.row(this.db, player);
    return r ? { rating: r.rating, league: this.league(r.rating).id, wins: r.wins, losses: r.losses } : null;
  }

  async leaderboard(limit: number) {
    const { rows } = await this.db.query<PlayerRow>(
      "SELECT player_id, rating, wins, losses, draws, defense FROM arena_players ORDER BY rating DESC, player_id LIMIT $1",
      [limit],
    );
    return rows.map((r, i) => ({ rank: i + 1, playerId: r.player_id, rating: r.rating, league: this.league(r.rating).id, wins: r.wins, losses: r.losses }));
  }
}
