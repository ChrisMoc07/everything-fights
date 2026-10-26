import type { Engine } from "../engine/index.js";

/** Minimal query interface satisfied by both PGlite and node-postgres clients. */
export interface Queryable {
  query(sql: string, params?: unknown[]): Promise<unknown>;
}

export const RECON_VIEWS = [
  "recon_coin_supply",
  "recon_unit_supply",
  "recon_coin_reservations",
  "recon_unit_reservations",
  "recon_ledger_balances",
  "recon_crossed_books",
] as const;

function parseMarket(market: string): { fighterType: string; version: number } {
  const i = market.lastIndexOf("_v");
  return { fighterType: market.slice(0, i), version: Number(market.slice(i + 2)) };
}

/**
 * Writes the engine's full state into an empty schema, inside the caller's transaction.
 *
 * This is a projection used for tests and for seeding: it proves the relational model
 * can hold exactly what the engine produces. The production service will instead write
 * each command's effects incrementally in its own transaction.
 */
export async function persistEngine(engine: Engine, db: Queryable): Promise<void> {
  const markets = new Set<string>(engine.issued.units.keys());
  for (const m of engine.books.keys()) markets.add(m);
  for (const o of engine.orders.values()) markets.add(o.market);

  for (const a of engine.accounts.values()) {
    await db.query("INSERT INTO accounts (id, kind) VALUES ($1, $2)", [
      a.id,
      a.id.startsWith("SYSTEM_") ? "system" : "player",
    ]);
    await db.query("INSERT INTO coin_balances (account_id, owned, reserved) VALUES ($1, $2, $3)", [
      a.id,
      a.coins.owned,
      a.coins.reserved,
    ]);
  }

  for (const m of markets) {
    const { fighterType, version } = parseMarket(m);
    await db.query("INSERT INTO markets (market, fighter_type, gameplay_version) VALUES ($1, $2, $3)", [
      m,
      fighterType,
      version,
    ]);
  }

  for (const a of engine.accounts.values()) {
    for (const [m, h] of a.units) {
      await db.query("INSERT INTO inventory (account_id, market, owned, reserved) VALUES ($1, $2, $3, $4)", [
        a.id,
        m,
        h.owned,
        h.reserved,
      ]);
    }
  }

  for (const ev of engine.events) {
    if (ev.type === "CoinsIssued") {
      await db.query(
        "INSERT INTO issuance_events (reward_ref, seq, account_id, kind, amount, reason) VALUES ($1, $2, $3, 'coins', $4, 'reward')",
        [ev.rewardRef, ev.seq, ev.accountId, ev.amount],
      );
    } else if (ev.type === "UnitsIssued") {
      await db.query(
        "INSERT INTO issuance_events (reward_ref, seq, account_id, kind, market, amount, reason) VALUES ($1, $2, $3, 'units', $4, $5, 'discovery')",
        [ev.rewardRef, ev.seq, ev.accountId, ev.market, ev.quantity],
      );
    }
  }

  for (const o of engine.orders.values()) {
    await db.query(
      `INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [o.id, o.seq, o.accountId, o.market, o.side, o.limitPrice, o.originalQty, o.remainingQty, o.state, o.requestKey],
    );
  }

  for (const t of engine.trades) {
    await db.query(
      `INSERT INTO trades (id, seq, market, buy_order_id, sell_order_id, buyer_id, seller_id, price, quantity, fee)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [t.id, t.seq, t.market, t.buyOrderId, t.sellOrderId, t.buyerId, t.sellerId, t.price, t.quantity, t.fee],
    );
  }

  for (const e of engine.ledger) {
    await db.query(
      "INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id, reward_ref, swap_id) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
      [e.id, e.seq, e.accountId, e.delta, e.reason, e.tradeId, e.rewardRef, e.swapId],
    );
  }

  for (const ev of engine.events) {
    const { eventId, seq, type, ...payload } = ev;
    await db.query("INSERT INTO outbox (event_id, seq, type, payload) VALUES ($1, $2, $3, $4)", [
      eventId,
      seq,
      type,
      JSON.stringify(payload),
    ]);
  }
}
