import type { Tx } from "../db/db.js";
import type { Command, CommandResult, Engine } from "../engine/index.js";

/** Test hook: called at named points inside the commit transaction. Throwing aborts the commit. */
export type FaultHook = (point: "afterCommandLog" | "afterBalances" | "afterTrades" | "beforeCommit") => void;

export interface Counts {
  commands: number;
  trades: number;
  ledger: number;
  events: number;
}

/** One logged command, with the engine's counters before and after it ran. */
export interface Written {
  cmd: Command;
  result: CommandResult;
  before: Counts;
  after: Counts;
}

const SEP = "\u0000";

/**
 * Writes a batch of commands and everything they touched, with one multi-row statement per
 * table instead of a dozen round trips per command. Balances, holdings and orders are written
 * once with their state at the end of the batch; trades, ledger rows and events in order.
 */
export async function writeBatch(tx: Tx, e: Engine, items: Written[], fault: FaultHook): Promise<void> {
  // serialize writers across processes too: everyone takes this row lock first
  const seq = await tx.query<{ last_command_id: number }>("SELECT last_command_id FROM sequencer WHERE id = 1 FOR UPDATE");
  const firstId = Number(seq.rows[0]!.last_command_id) + 1;
  if (firstId !== items[0]!.before.commands + 1) {
    throw new Error(`command log out of sync: db next ${firstId}, memory ${items[0]!.before.commands + 1}`);
  }
  const lastId = firstId + items.length - 1;

  await tx.query(
    `INSERT INTO command_log (id, account_id, request_key, command, result)
     SELECT id, a, k, c::jsonb, r::jsonb FROM unnest($1::bigint[], $2::text[], $3::text[], $4::text[], $5::text[]) AS u(id, a, k, c, r)`,
    [
      items.map((_, i) => firstId + i),
      items.map((x) => x.cmd.accountId),
      items.map((x) => x.cmd.requestKey),
      items.map((x) => JSON.stringify(x.cmd)),
      items.map((x) => JSON.stringify(x.result)),
    ],
  );
  fault("afterCommandLog");

  // rejections are only logged, so a retry sees them; they change nothing else
  const ok = items.filter((x) => x.result.ok);
  if (!ok.length) {
    await tx.query("UPDATE sequencer SET last_command_id = $1 WHERE id = 1", [lastId]);
    return;
  }

  // ---- everything the batch touched
  const accounts = new Set<string>([e.config.feeAccountId]);
  const holdings = new Set<string>();
  const orders = new Set<string>();
  const markets = new Set<string>();
  for (const { cmd, result, before, after } of ok) {
    accounts.add(cmd.accountId);
    if ("market" in cmd) {
      markets.add(cmd.market);
      holdings.add(cmd.accountId + SEP + cmd.market);
    }
    if (cmd.type === "swap") {
      accounts.add(cmd.counterpartyId);
      for (const m of [...Object.keys(cmd.give.units), ...Object.keys(cmd.get.units)]) {
        markets.add(m);
        holdings.add(cmd.accountId + SEP + m).add(cmd.counterpartyId + SEP + m);
      }
    }
    if (result.ok && result.orderId) {
      const o = e.orders.get(result.orderId)!;
      orders.add(o.id);
      markets.add(o.market);
      holdings.add(o.accountId + SEP + o.market);
    }
    for (const t of e.trades.slice(before.trades, after.trades)) {
      accounts.add(t.buyerId).add(t.sellerId);
      orders.add(t.buyOrderId).add(t.sellOrderId);
      holdings.add(t.buyerId + SEP + t.market).add(t.sellerId + SEP + t.market);
    }
  }
  const from = ok[0]!.before;
  const to = ok[ok.length - 1]!.after;
  const trades = e.trades.slice(from.trades, to.trades);
  const ledger = e.ledger.slice(from.ledger, to.ledger);
  const events = e.events.slice(from.events, to.events);

  // ---- parents before children, for the foreign keys
  const ids = [...accounts];
  await tx.query(
    `INSERT INTO accounts (id, kind) SELECT id, CASE WHEN id LIKE 'SYSTEM\\_%' THEN 'system' ELSE 'player' END FROM unnest($1::text[]) AS u(id)
     ON CONFLICT (id) DO NOTHING`,
    [ids],
  );
  await tx.query(
    `INSERT INTO coin_balances (account_id, owned, reserved) SELECT * FROM unnest($1::text[], $2::bigint[], $3::bigint[])
     ON CONFLICT (account_id) DO UPDATE SET owned = EXCLUDED.owned, reserved = EXCLUDED.reserved`,
    [ids, ids.map((id) => e.coins(id).owned), ids.map((id) => e.coins(id).reserved)],
  );
  const ms = [...markets];
  if (ms.length) {
    await tx.query(
      `INSERT INTO markets (market, fighter_type, gameplay_version)
       SELECT m, left(m, length(m) - position('v_' IN reverse(m)) - 1), split_part(m, '_v', -1)::int FROM unnest($1::text[]) AS u(m)
       ON CONFLICT (market) DO NOTHING`,
      [ms],
    );
  }
  const hs = [...holdings].map((k) => k.split(SEP) as [string, string]);
  if (hs.length) {
    await tx.query(
      `INSERT INTO inventory (account_id, market, owned, reserved) SELECT * FROM unnest($1::text[], $2::text[], $3::bigint[], $4::bigint[])
       ON CONFLICT (account_id, market) DO UPDATE SET owned = EXCLUDED.owned, reserved = EXCLUDED.reserved`,
      [hs.map((h) => h[0]), hs.map((h) => h[1]), hs.map(([a, m]) => e.holding(a, m).owned), hs.map(([a, m]) => e.holding(a, m).reserved)],
    );
  }
  fault("afterBalances");

  interface Issue { ref: string; seq: number; acct: string; kind: string; market: string | null; amount: number; reason: string }
  const issued = events.flatMap((ev): Issue[] =>
    ev.type === "CoinsIssued"
      ? [{ ref: ev.rewardRef, seq: ev.seq, acct: ev.accountId, kind: "coins", market: null, amount: ev.amount, reason: "reward" }]
      : ev.type === "UnitsIssued"
        ? [{ ref: ev.rewardRef, seq: ev.seq, acct: ev.accountId, kind: "units", market: ev.market, amount: ev.quantity, reason: "discovery" }]
        : [],
  );
  if (issued.length) {
    await tx.query(
      `INSERT INTO issuance_events (reward_ref, seq, account_id, kind, market, amount, reason)
       SELECT * FROM unnest($1::text[], $2::bigint[], $3::text[], $4::text[], $5::text[], $6::bigint[], $7::text[])`,
      [issued.map((i) => i.ref), issued.map((i) => i.seq), issued.map((i) => i.acct), issued.map((i) => i.kind),
        issued.map((i) => i.market), issued.map((i) => i.amount), issued.map((i) => i.reason)],
    );
  }

  const os = [...orders].map((id) => e.orders.get(id)!);
  if (os.length) {
    await tx.query(
      `INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key)
       SELECT * FROM unnest($1::text[], $2::bigint[], $3::text[], $4::text[], $5::text[], $6::bigint[], $7::bigint[], $8::bigint[], $9::text[], $10::text[])
       ON CONFLICT (id) DO UPDATE SET remaining_qty = EXCLUDED.remaining_qty, state = EXCLUDED.state, updated_at = now()`,
      [os.map((o) => o.id), os.map((o) => o.seq), os.map((o) => o.accountId), os.map((o) => o.market), os.map((o) => o.side),
        os.map((o) => o.limitPrice), os.map((o) => o.originalQty), os.map((o) => o.remainingQty), os.map((o) => o.state), os.map((o) => o.requestKey)],
    );
  }

  if (trades.length) {
    await tx.query(
      `INSERT INTO trades (id, seq, market, buy_order_id, sell_order_id, buyer_id, seller_id, price, quantity, fee)
       SELECT * FROM unnest($1::text[], $2::bigint[], $3::text[], $4::text[], $5::text[], $6::text[], $7::text[], $8::bigint[], $9::bigint[], $10::bigint[])`,
      [trades.map((t) => t.id), trades.map((t) => t.seq), trades.map((t) => t.market), trades.map((t) => t.buyOrderId),
        trades.map((t) => t.sellOrderId), trades.map((t) => t.buyerId), trades.map((t) => t.sellerId), trades.map((t) => t.price),
        trades.map((t) => t.quantity), trades.map((t) => t.fee)],
    );
  }
  if (ledger.length) {
    await tx.query(
      `INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id, reward_ref, swap_id)
       SELECT * FROM unnest($1::bigint[], $2::bigint[], $3::text[], $4::bigint[], $5::text[], $6::text[], $7::text[], $8::text[])`,
      [ledger.map((l) => l.id), ledger.map((l) => l.seq), ledger.map((l) => l.accountId), ledger.map((l) => l.delta),
        ledger.map((l) => l.reason), ledger.map((l) => l.tradeId), ledger.map((l) => l.rewardRef), ledger.map((l) => l.swapId)],
    );
  }
  fault("afterTrades");

  if (events.length) {
    await tx.query(
      `INSERT INTO outbox (event_id, seq, type, payload) SELECT i, s, t, p::jsonb FROM unnest($1::bigint[], $2::bigint[], $3::text[], $4::text[]) AS u(i, s, t, p)`,
      [events.map((ev) => ev.eventId), events.map((ev) => ev.seq), events.map((ev) => ev.type),
        events.map(({ eventId: _i, seq: _s, type: _t, ...payload }) => JSON.stringify(payload))],
    );
  }
  await tx.query(
    `INSERT INTO request_log (account_id, request_key, fingerprint, result)
     SELECT a, k, f, r::jsonb FROM unnest($1::text[], $2::text[], $3::text[], $4::text[]) AS u(a, k, f, r)`,
    [ok.map((x) => x.cmd.accountId), ok.map((x) => x.cmd.requestKey), ok.map((x) => JSON.stringify(x.cmd)), ok.map((x) => JSON.stringify(x.result))],
  );

  const lastEvent = events.at(-1)?.eventId ?? null;
  await tx.query(
    "UPDATE sequencer SET last_command_id = $1, next_event_id = COALESCE($2::bigint + 1, next_event_id) WHERE id = 1",
    [lastId, lastEvent],
  );
  fault("beforeCommit");
}
