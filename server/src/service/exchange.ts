import type { Db, Tx } from "../db/db.js";
import { Engine, type Command, type CommandResult, type EngineConfig } from "../engine/index.js";

/** Test hook: called at named points inside the commit transaction. Throwing aborts the commit. */
export type FaultHook = (point: "afterCommandLog" | "afterBalances" | "afterTrades" | "beforeCommit") => void;

/**
 * The engine plus the database. Commands go through one queue, one at a time:
 *   1. apply it in memory
 *   2. write the command, its result and every touched row in one transaction
 *   3. if that write fails, throw memory away and rebuild it from the database
 * So memory and disk never disagree. Only run one Exchange per database.
 */
export class Exchange {
  private engine: Engine;
  private queue: Promise<unknown> = Promise.resolve();
  fault: FaultHook | null = null;

  private constructor(
    private readonly db: Db,
    private readonly config: Partial<EngineConfig>,
  ) {
    this.engine = new Engine(config);
  }

  /** Opens the exchange, rebuilding the engine by replaying the durable command log. */
  static async open(db: Db, config: Partial<EngineConfig> = {}): Promise<Exchange> {
    const x = new Exchange(db, config);
    await x.reload();
    return x;
  }

  /** Read-only view of current state (for queries). Do not mutate. */
  get state(): Engine {
    return this.engine;
  }

  /**
   * Run one command. `precheck` runs in the queue just before it and can refuse with a code.
   * Retries of a request we already have skip the precheck, so they get their original answer.
   */
  execute(cmd: Command, precheck?: () => string | null): Promise<CommandResult> {
    const run = this.queue.then(() => {
      if (precheck && !this.engine.hasRequest(cmd.accountId, cmd.requestKey)) {
        const code = precheck();
        if (code) return { ok: false, code } as CommandResult;
      }
      return this.apply(cmd);
    });
    this.queue = run.catch(() => {});
    return run;
  }

  /** Rebuilds memory from the command log. */
  async reload(): Promise<void> {
    const fresh = new Engine(this.config);
    const { rows } = await this.db.query<{ command: Command }>("SELECT command FROM command_log ORDER BY id");
    for (const r of rows) fresh.execute(r.command);
    this.engine = fresh;
  }

  private async apply(cmd: Command): Promise<CommandResult> {
    const e = this.engine;
    const before = {
      commands: e.commandLog.length,
      trades: e.trades.length,
      ledger: e.ledger.length,
      events: e.events.length,
    };
    const result = e.execute(cmd);

    // Replays and malformed requests change nothing and are not logged.
    if (e.commandLog.length === before.commands) return result;

    try {
      await this.db.transaction((tx) => this.persist(tx, cmd, result, before));
    } catch (err) {
      await this.reload();
      throw err;
    }
    return result;
  }

  private async persist(
    tx: Tx,
    cmd: Command,
    result: CommandResult,
    before: { commands: number; trades: number; ledger: number; events: number },
  ): Promise<void> {
    const e = this.engine;
    const fault = (p: Parameters<FaultHook>[0]) => this.fault?.(p);

    // Serialize writers across processes too: everyone takes this row lock first.
    const seqRow = await tx.query<{ last_command_id: number }>(
      "SELECT last_command_id FROM sequencer WHERE id = 1 FOR UPDATE",
    );
    const commandId = Number(seqRow.rows[0]!.last_command_id) + 1;
    if (commandId !== e.commandLog.length) {
      throw new Error(`command log out of sync: db next ${commandId}, memory ${e.commandLog.length}`);
    }

    await tx.query(
      "INSERT INTO command_log (id, account_id, request_key, command, result) VALUES ($1, $2, $3, $4, $5)",
      [commandId, cmd.accountId, cmd.requestKey, JSON.stringify(cmd), JSON.stringify(result)],
    );
    fault("afterCommandLog");

    if (!result.ok) {
      // A rejection changes no state; the log row is enough for the retry to see it.
      await tx.query("UPDATE sequencer SET last_command_id = $1 WHERE id = 1", [commandId]);
      return;
    }

    const newTrades = e.trades.slice(before.trades);
    const newLedger = e.ledger.slice(before.ledger);
    const newEvents = e.events.slice(before.events);

    // ---- what this command touched
    const accounts = new Set<string>([cmd.accountId, e.config.feeAccountId]);
    const holdings = new Set<string>(); // "account\0market"
    const orders = new Set<string>();
    const markets = new Set<string>();
    if ("market" in cmd) {
      markets.add(cmd.market);
      holdings.add(`${cmd.accountId}\u0000${cmd.market}`);
    }
    if (result.orderId) {
      orders.add(result.orderId);
      const o = e.orders.get(result.orderId)!;
      markets.add(o.market);
      holdings.add(`${o.accountId}\u0000${o.market}`);
    }
    if (cmd.type === "swap") {
      accounts.add(cmd.counterpartyId);
      for (const m of [...Object.keys(cmd.give.units), ...Object.keys(cmd.get.units)]) {
        markets.add(m);
        holdings.add(`${cmd.accountId}\u0000${m}`).add(`${cmd.counterpartyId}\u0000${m}`);
      }
    }
    for (const t of newTrades) {
      accounts.add(t.buyerId).add(t.sellerId);
      orders.add(t.buyOrderId).add(t.sellOrderId);
      holdings.add(`${t.buyerId}\u0000${t.market}`).add(`${t.sellerId}\u0000${t.market}`);
    }

    // ---- write it (parents before children for foreign keys)
    for (const id of accounts) {
      await tx.query("INSERT INTO accounts (id, kind) VALUES ($1, $2) ON CONFLICT (id) DO NOTHING", [
        id,
        id.startsWith("SYSTEM_") ? "system" : "player",
      ]);
      const c = e.coins(id);
      await tx.query(
        `INSERT INTO coin_balances (account_id, owned, reserved) VALUES ($1, $2, $3)
         ON CONFLICT (account_id) DO UPDATE SET owned = EXCLUDED.owned, reserved = EXCLUDED.reserved`,
        [id, c.owned, c.reserved],
      );
    }
    for (const m of markets) {
      const i = m.lastIndexOf("_v");
      await tx.query(
        "INSERT INTO markets (market, fighter_type, gameplay_version) VALUES ($1, $2, $3) ON CONFLICT (market) DO NOTHING",
        [m, m.slice(0, i), Number(m.slice(i + 2))],
      );
    }
    for (const key of holdings) {
      const [acct, market] = key.split("\u0000") as [string, string];
      const h = e.holding(acct, market);
      await tx.query(
        `INSERT INTO inventory (account_id, market, owned, reserved) VALUES ($1, $2, $3, $4)
         ON CONFLICT (account_id, market) DO UPDATE SET owned = EXCLUDED.owned, reserved = EXCLUDED.reserved`,
        [acct, market, h.owned, h.reserved],
      );
    }
    fault("afterBalances");

    for (const ev of newEvents) {
      if (ev.type === "CoinsIssued") {
        await tx.query(
          "INSERT INTO issuance_events (reward_ref, seq, account_id, kind, amount, reason) VALUES ($1, $2, $3, 'coins', $4, 'reward')",
          [ev.rewardRef, ev.seq, ev.accountId, ev.amount],
        );
      } else if (ev.type === "UnitsIssued") {
        await tx.query(
          "INSERT INTO issuance_events (reward_ref, seq, account_id, kind, market, amount, reason) VALUES ($1, $2, $3, 'units', $4, $5, 'discovery')",
          [ev.rewardRef, ev.seq, ev.accountId, ev.market, ev.quantity],
        );
      }
    }

    for (const id of orders) {
      const o = e.orders.get(id)!;
      await tx.query(
        `INSERT INTO orders (id, seq, account_id, market, side, limit_price, original_qty, remaining_qty, state, request_key)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
         ON CONFLICT (id) DO UPDATE SET remaining_qty = EXCLUDED.remaining_qty, state = EXCLUDED.state, updated_at = now()`,
        [o.id, o.seq, o.accountId, o.market, o.side, o.limitPrice, o.originalQty, o.remainingQty, o.state, o.requestKey],
      );
    }

    for (const t of newTrades) {
      await tx.query(
        `INSERT INTO trades (id, seq, market, buy_order_id, sell_order_id, buyer_id, seller_id, price, quantity, fee)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
        [t.id, t.seq, t.market, t.buyOrderId, t.sellOrderId, t.buyerId, t.sellerId, t.price, t.quantity, t.fee],
      );
    }
    for (const l of newLedger) {
      await tx.query(
        "INSERT INTO ledger_entries (id, seq, account_id, delta, reason, trade_id, reward_ref, swap_id) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
        [l.id, l.seq, l.accountId, l.delta, l.reason, l.tradeId, l.rewardRef, l.swapId],
      );
    }
    fault("afterTrades");

    for (const ev of newEvents) {
      const { eventId, seq, type, ...payload } = ev;
      await tx.query("INSERT INTO outbox (event_id, seq, type, payload) VALUES ($1, $2, $3, $4)", [
        eventId,
        seq,
        type,
        JSON.stringify(payload),
      ]);
    }
    await tx.query(
      "INSERT INTO request_log (account_id, request_key, fingerprint, result) VALUES ($1, $2, $3, $4)",
      [cmd.accountId, cmd.requestKey, JSON.stringify(cmd), JSON.stringify(result)],
    );

    const lastEvent = newEvents.at(-1)?.eventId ?? null;
    await tx.query(
      "UPDATE sequencer SET last_command_id = $1, next_event_id = COALESCE($2::bigint + 1, next_event_id) WHERE id = 1",
      [commandId, lastEvent],
    );
    fault("beforeCommit");
  }
}
