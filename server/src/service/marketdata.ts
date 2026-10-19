import type { Db } from "../db/db.js";
import type { Engine } from "../engine/index.js";

export interface Candle {
  /** Bucket start, unix seconds. */
  t: number;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
  trades: number;
}

interface TradeRow {
  market: string;
  price: number;
  quantity: number;
  t: number;
}

const toNum = (r: TradeRow): TradeRow => ({ market: r.market, price: Number(r.price), quantity: Number(r.quantity), t: Number(r.t) });

/**
 * Candles for one market, oldest first. Quiet buckets repeat the last close with volume 0 so
 * charts don't have holes. Nothing before the first trade.
 */
export async function candles(db: Db, market: string, bucketSec: number, limit: number, now: Date): Promise<Candle[]> {
  const end = Math.floor(now.getTime() / 1000 / bucketSec) * bucketSec;
  const start = end - (limit - 1) * bucketSec;
  const { rows } = await db.query<TradeRow>(
    `SELECT market, price, quantity, extract(epoch FROM executed_at)::float8 AS t
       FROM trades WHERE market = $1 AND executed_at >= to_timestamp($2) ORDER BY seq`,
    [market, start],
  );
  const prior = await db.query<{ price: number }>(
    "SELECT price FROM trades WHERE market = $1 AND executed_at < to_timestamp($2) ORDER BY seq DESC LIMIT 1",
    [market, start],
  );
  return bucketize(rows.map(toNum), start, end, bucketSec, prior.rows[0] ? Number(prior.rows[0].price) : null);
}

export function bucketize(trades: TradeRow[], start: number, end: number, bucketSec: number, priorClose: number | null): Candle[] {
  const byBucket = new Map<number, TradeRow[]>();
  for (const tr of trades) {
    const b = Math.floor(tr.t / bucketSec) * bucketSec;
    if (b < start || b > end) continue;
    if (!byBucket.has(b)) byBucket.set(b, []);
    byBucket.get(b)!.push(tr);
  }
  const out: Candle[] = [];
  let last = priorClose;
  for (let b = start; b <= end; b += bucketSec) {
    const ts = byBucket.get(b);
    if (ts && ts.length) {
      const prices = ts.map((x) => x.price);
      out.push({
        t: b,
        open: ts[0]!.price,
        high: Math.max(...prices),
        low: Math.min(...prices),
        close: ts.at(-1)!.price,
        volume: ts.reduce((s, x) => s + x.quantity, 0),
        trades: ts.length,
      });
      last = ts.at(-1)!.price;
    } else if (last !== null) {
      out.push({ t: b, open: last, high: last, low: last, close: last, volume: 0, trades: 0 });
    }
  }
  return out;
}

export interface MarketSummary {
  market: string;
  last: number | null;
  /** Percent change of the last price over 24 hours; null without a reference price. */
  change24h: number | null;
  volume24h: number;
  bestBid: number | null;
  bestAsk: number | null;
  /** Hourly closes for the last 24 hours (sparkline), oldest first. */
  spark: number[];
}

/** One row per market for the market list: price, 24h change, volume, spread and a sparkline. */
export async function overview(db: Db, engine: Engine, markets: string[], now: Date): Promise<MarketSummary[]> {
  const hour = 3600;
  const end = Math.floor(now.getTime() / 1000 / hour) * hour;
  const start = end - 23 * hour;
  const since = now.getTime() / 1000 - 24 * hour;
  const recent = await db.query<TradeRow>(
    `SELECT market, price, quantity, extract(epoch FROM executed_at)::float8 AS t
       FROM trades WHERE executed_at >= to_timestamp($1) ORDER BY seq`,
    [Math.min(start, since)],
  );
  const prior = await db.query<{ market: string; price: number }>(
    `SELECT DISTINCT ON (market) market, price FROM trades
      WHERE executed_at < to_timestamp($1) ORDER BY market, seq DESC`,
    [Math.min(start, since)],
  );
  const priorClose = new Map(prior.rows.map((r) => [r.market, Number(r.price)]));
  const byMarket = new Map<string, TradeRow[]>();
  for (const r of recent.rows.map(toNum)) {
    if (!byMarket.has(r.market)) byMarket.set(r.market, []);
    byMarket.get(r.market)!.push(r);
  }

  return markets.map((m) => {
    const ts = byMarket.get(m) ?? [];
    const in24 = ts.filter((x) => x.t >= since);
    const before = ts.filter((x) => x.t < since);
    const reference = before.length ? before.at(-1)!.price : (priorClose.get(m) ?? (in24[0]?.price ?? null));
    const last = in24.length ? in24.at(-1)!.price : reference;
    const book = engine.books.get(m);
    const spark = bucketize(ts, start, end, hour, priorClose.get(m) ?? null).map((c) => c.close);
    return {
      market: m,
      last,
      change24h: last !== null && reference ? Math.round(((last - reference) / reference) * 1000) / 10 : null,
      volume24h: in24.reduce((s, x) => s + x.quantity, 0),
      bestBid: book?.bids[0]?.limitPrice ?? null,
      bestAsk: book?.asks[0]?.limitPrice ?? null,
      spark,
    };
  });
}

export interface LeaderRow {
  rank: number;
  playerId: string;
  /** Distinct fighter types owned. */
  fighters: number;
  units: number;
}

/** Players ranked by how many different fighters they own, then total units, then name. */
export function leaderboard(engine: Engine, limit: number): LeaderRow[] {
  const rows: Omit<LeaderRow, "rank">[] = [];
  for (const [id, acct] of engine.accounts) {
    if (id.startsWith("SYSTEM_")) continue;
    let fighters = 0;
    let units = 0;
    for (const h of acct.units.values()) {
      if (h.owned > 0) {
        fighters += 1;
        units += h.owned;
      }
    }
    if (fighters > 0) rows.push({ playerId: id, fighters, units });
  }
  rows.sort((a, b) => b.fighters - a.fighters || b.units - a.units || a.playerId.localeCompare(b.playerId));
  // standard competition ranking: ties share a rank
  const out: LeaderRow[] = [];
  rows.forEach((r, i) => {
    const prev = out[i - 1];
    const rank = prev && prev.fighters === r.fighters && prev.units === r.units ? prev.rank : i + 1;
    out.push({ rank, ...r });
  });
  return out.slice(0, limit);
}
