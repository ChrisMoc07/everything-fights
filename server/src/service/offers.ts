import type { Catalog } from "../catalog.js";
import { marketFor } from "../catalog.js";
import type { Db } from "../db/db.js";
import type { Bundle } from "../engine/index.js";
import type { Notifier } from "../push/notifier.js";
import type { Exchange } from "./exchange.js";
import type { Safety } from "./safety.js";
import type { TextGuard } from "./textguard.js";

/** What one side puts on the table. Fighters are catalog ids, not markets. */
export interface Stake {
  coins: number;
  fighters: Record<string, number>;
}

export type OfferStatus = "open" | "accepted" | "declined" | "canceled" | "expired";

export interface Offer {
  id: number;
  from: string;
  to: string;
  give: Stake;
  want: Stake;
  note: string;
  status: OfferStatus;
  createdAt: string;
  expiresAt: string;
  resolvedAt: string | null;
}

export type OfferError =
  | "BAD_OFFER"
  | "UNKNOWN_FIGHTER"
  | "PLAYER_NOT_FOUND"
  | "SELF_OFFER"
  | "TOO_MANY_OFFERS"
  | "OFFER_NOT_FOUND"
  | "OFFER_NOT_OPEN"
  | "REQUEST_KEY_REUSED"
  | "OFFER_LIMIT_REACHED"
  | "NOTE_NOT_ALLOWED"
  | "INSUFFICIENT_COINS"
  | "INSUFFICIENT_UNITS"
  | "COUNTERPARTY_INSUFFICIENT";

export class OfferRejected extends Error {
  constructor(readonly code: OfferError) {
    super(code);
  }
}

export interface OfferLimits {
  /** How long an offer stays open. */
  ttlHours: number;
  /** Open outgoing offers per player. */
  maxOpen: number;
  /** Offers a player can send in 24 hours. */
  maxPerDay: number;
  maxCoins: number;
  maxPerFighter: number;
}

const DEFAULTS: OfferLimits = { ttlHours: 72, maxOpen: 10, maxPerDay: 30, maxCoins: 1_000_000, maxPerFighter: 100 };

/** Optional checks wired in by the server: blocks and note filtering. */
export interface OfferGuards {
  safety?: Safety;
  notes?: TextGuard;
  notifier?: Notifier;
}

interface Row {
  id: number;
  from_player: string;
  to_player: string;
  request_key: string;
  give: Stake;
  want: Stake;
  note: string;
  status: "open" | "accepted" | "declined" | "canceled";
  created_at: unknown;
  expires_at: unknown;
  resolved_at: unknown;
}

const iso = (d: unknown) => new Date(d as string).toISOString();
const swapIdFor = (id: number) => `offer:${id}`;

/**
 * Player-to-player trades. You offer some coins and fighters for some of theirs.
 * Nothing is locked while it's open; when they accept, the engine settles both sides in
 * one swap, or refuses if either side no longer has the goods.
 */
export class Offers {
  readonly limits: OfferLimits;
  private queue: Promise<unknown> = Promise.resolve();

  constructor(
    private readonly db: Db,
    private readonly exchange: Exchange,
    private readonly catalog: Catalog,
    private readonly now: () => Date = () => new Date(),
    limits: Partial<OfferLimits> = {},
    private readonly guards: OfferGuards = {},
  ) {
    this.limits = { ...DEFAULTS, ...limits };
  }

  private serial<T>(fn: () => Promise<T>): Promise<T> {
    const run = this.queue.then(fn, fn);
    this.queue = run.catch(() => {});
    return run;
  }

  /** Stake -> engine bundle. Throws on anything malformed. */
  private bundle(s: Stake): Bundle {
    const { maxCoins, maxPerFighter } = this.limits;
    if (!Number.isSafeInteger(s.coins) || s.coins < 0 || s.coins > maxCoins) throw new OfferRejected("BAD_OFFER");
    const units: Record<string, number> = {};
    for (const [id, q] of Object.entries(s.fighters)) {
      const m = marketFor(this.catalog, id);
      if (!m) throw new OfferRejected("UNKNOWN_FIGHTER");
      if (!Number.isSafeInteger(q) || q < 1 || q > maxPerFighter) throw new OfferRejected("BAD_OFFER");
      units[m] = q;
    }
    return { coins: s.coins, units };
  }

  /** What stops this player handing the bundle over right now, if anything. */
  private shortfall(player: string, b: Bundle): "INSUFFICIENT_COINS" | "INSUFFICIENT_UNITS" | null {
    const e = this.exchange.state;
    const c = e.coins(player);
    if (c.owned - c.reserved < b.coins) return "INSUFFICIENT_COINS";
    for (const [m, q] of Object.entries(b.units)) {
      const h = e.holding(player, m);
      if (h.owned - h.reserved < q) return "INSUFFICIENT_UNITS";
    }
    return null;
  }

  private view(r: Row): Offer {
    const expired = r.status === "open" && new Date(r.expires_at as string) <= this.now();
    // a crash between the swap and the status write still reads as accepted
    const settled = r.status === "open" && this.exchange.state.hasSwap(swapIdFor(Number(r.id)));
    return {
      id: Number(r.id),
      from: r.from_player,
      to: r.to_player,
      give: r.give,
      want: r.want,
      note: r.note,
      status: settled ? "accepted" : expired ? "expired" : r.status,
      createdAt: iso(r.created_at),
      expiresAt: iso(r.expires_at),
      resolvedAt: r.resolved_at ? iso(r.resolved_at) : null,
    };
  }

  async create(from: string, requestKey: string, input: { to: string; give: Stake; want: Stake; note?: string }) {
    return this.serial(async () => {
      const note = (input.note ?? "").trim();
      const prior = await this.db.query<Row>("SELECT * FROM trade_offers WHERE from_player = $1 AND request_key = $2", [from, requestKey]);
      if (prior.rows[0]) {
        const p = prior.rows[0];
        const match = p.to_player === input.to && sameStake(p.give, input.give) && sameStake(p.want, input.want) && p.note === note;
        if (!match) throw new OfferRejected("REQUEST_KEY_REUSED");
        return { offer: this.view(p), replayed: true };
      }

      if (input.to === from) throw new OfferRejected("SELF_OFFER");
      if (!this.exchange.state.accounts.has(input.to)) throw new OfferRejected("PLAYER_NOT_FOUND");
      // a block looks the same as a missing player, so nobody learns they were blocked
      if (await this.guards.safety?.between(from, input.to)) throw new OfferRejected("PLAYER_NOT_FOUND");
      if (note && this.guards.notes?.check(note)) throw new OfferRejected("NOTE_NOT_ALLOWED");
      const give = this.bundle(input.give);
      const want = this.bundle(input.want);
      if (give.coins === 0 && want.coins === 0 && !Object.keys(give.units).length && !Object.keys(want.units).length) {
        throw new OfferRejected("BAD_OFFER");
      }
      const short = this.shortfall(from, give);
      if (short) throw new OfferRejected(short);

      const now = this.now();
      const open = await this.db.query<{ n: number }>(
        "SELECT count(*)::int AS n FROM trade_offers WHERE from_player = $1 AND status = 'open' AND expires_at > $2",
        [from, now],
      );
      if (Number(open.rows[0]?.n ?? 0) >= this.limits.maxOpen) throw new OfferRejected("TOO_MANY_OFFERS");
      const today = await this.db.query<{ n: number }>(
        "SELECT count(*)::int AS n FROM trade_offers WHERE from_player = $1 AND created_at > $2",
        [from, new Date(now.getTime() - 86_400_000)],
      );
      if (Number(today.rows[0]?.n ?? 0) >= this.limits.maxPerDay) throw new OfferRejected("OFFER_LIMIT_REACHED");

      const expires = new Date(now.getTime() + this.limits.ttlHours * 3_600_000);
      const { rows } = await this.db.query<Row>(
        `INSERT INTO trade_offers (from_player, to_player, request_key, give, want, note, created_at, expires_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
        [from, input.to, requestKey, JSON.stringify(input.give), JSON.stringify(input.want), note, now, expires],
      );
      const offer = this.view(rows[0]!);
      await this.guards.notifier?.notify(input.to, "offer", `${from} sent you an offer`, `${describe(input.give)} for ${describe(input.want)}`, {
        offerId: offer.id,
      });
      return { offer, replayed: false };
    });
  }

  async list(player: string, limit = 50) {
    const q = (col: string) =>
      this.db.query<Row>(`SELECT * FROM trade_offers WHERE ${col} = $1 ORDER BY id DESC LIMIT $2`, [player, limit]);
    const [incoming, outgoing] = await Promise.all([q("to_player"), q("from_player")]);
    return { incoming: incoming.rows.map((r) => this.view(r)), outgoing: outgoing.rows.map((r) => this.view(r)) };
  }

  private async load(id: number): Promise<Row | null> {
    const { rows } = await this.db.query<Row>("SELECT * FROM trade_offers WHERE id = $1", [id]);
    return rows[0] ?? null;
  }

  private async close(id: number, status: Row["status"]): Promise<Offer> {
    const { rows } = await this.db.query<Row>(
      "UPDATE trade_offers SET status = $2, resolved_at = $3 WHERE id = $1 RETURNING *",
      [id, status, this.now()],
    );
    return this.view(rows[0]!);
  }

  /** The receiver says yes. Both sides move in one engine command. Safe to retry. */
  async accept(player: string, id: number): Promise<{ offer: Offer; replayed: boolean }> {
    return this.serial(async () => {
      const r = await this.load(id);
      if (!r || r.to_player !== player) throw new OfferRejected("OFFER_NOT_FOUND");
      const v = this.view(r);
      if (v.status === "open" && (await this.guards.safety?.between(r.from_player, player))) throw new OfferRejected("OFFER_NOT_OPEN");
      if (v.status === "accepted") {
        if (r.status !== "accepted") return { offer: await this.close(id, "accepted"), replayed: true };
        return { offer: v, replayed: true };
      }
      if (v.status !== "open") throw new OfferRejected("OFFER_NOT_OPEN");

      // the receiver gives what the sender wants, and gets what the sender gives
      const res = await this.exchange.execute({
        type: "swap",
        accountId: player,
        requestKey: swapIdFor(id),
        swapId: swapIdFor(id),
        counterpartyId: r.from_player,
        give: this.bundle(r.want),
        get: this.bundle(r.give),
      });
      if (!res.ok) {
        const code = res.code;
        if (code === "INSUFFICIENT_COINS" || code === "INSUFFICIENT_UNITS" || code === "COUNTERPARTY_INSUFFICIENT") {
          throw new OfferRejected(code);
        }
        throw new OfferRejected("BAD_OFFER");
      }
      const done = await this.close(id, "accepted");
      await this.guards.notifier?.notify(r.from_player, "offer_accepted", `${player} took your offer`, "The trade went through.", { offerId: id });
      return { offer: done, replayed: false };
    });
  }

  /** Receiver says no. */
  decline(player: string, id: number) {
    return this.end(player, id, "to_player", "declined");
  }

  /** Sender takes it back. */
  cancel(player: string, id: number) {
    return this.end(player, id, "from_player", "canceled");
  }

  private end(player: string, id: number, who: "to_player" | "from_player", status: "declined" | "canceled") {
    return this.serial(async () => {
      const r = await this.load(id);
      if (!r || r[who] !== player) throw new OfferRejected("OFFER_NOT_FOUND");
      const v = this.view(r);
      if (v.status === status) return v;
      if (v.status !== "open") throw new OfferRejected("OFFER_NOT_OPEN");
      return this.close(id, status);
    });
  }
}

/** "2 mug, 50 coins" for a notification. Ids, not names: the server has no display names. */
function describe(s: Stake): string {
  const parts = Object.entries(s.fighters).map(([id, n]) => (n === 1 ? id.replace(/_/g, " ") : `${n} ${id.replace(/_/g, " ")}`));
  if (s.coins > 0) parts.push(`${s.coins} coins`);
  return parts.length ? parts.join(", ") : "nothing";
}

function sameStake(a: Stake, b: Stake): boolean {
  if (a.coins !== b.coins) return false;
  const ka = Object.keys(a.fighters).sort();
  const kb = Object.keys(b.fighters).sort();
  return ka.join(",") === kb.join(",") && ka.every((k) => a.fighters[k] === b.fighters[k]);
}
