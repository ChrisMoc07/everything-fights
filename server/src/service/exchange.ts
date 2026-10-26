import type { Db } from "../db/db.js";
import { Engine, type Command, type CommandResult, type EngineConfig } from "../engine/index.js";
import { type Counts, type FaultHook, type Written, writeBatch } from "./batchWriter.js";

export type { FaultHook } from "./batchWriter.js";

interface Waiting {
  cmd: Command;
  precheck?: () => string | null;
  resolve: (r: CommandResult) => void;
  reject: (e: unknown) => void;
}

/** Most commands written in one transaction. */
const MAX_BATCH = 64;

/**
 * The engine plus the database. Commands apply one at a time, in order:
 *   1. apply each waiting command in memory
 *   2. write them all, with every row they touched, in one transaction (group commit)
 *   3. only then answer the callers
 *   4. if that write fails, throw memory away, rebuild it from the database, and fail them all
 * So memory and disk never disagree, and nobody hears "done" before it's on disk.
 * Only run one Exchange per database.
 */
export class Exchange {
  private engine: Engine;
  private waiting: Waiting[] = [];
  private draining = false;
  fault: FaultHook | null = null;
  /** How many commands went into each transaction, for the load test. */
  readonly batchSizes: number[] = [];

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
    return new Promise((resolve, reject) => {
      this.waiting.push({ cmd, precheck, resolve, reject });
      if (!this.draining) {
        this.draining = true;
        // let callers in the same tick join this batch
        queueMicrotask(() => void this.drain());
      }
    });
  }

  private async drain() {
    try {
      while (this.waiting.length) await this.runBatch(this.waiting.splice(0, MAX_BATCH));
    } finally {
      this.draining = false;
    }
  }

  private async runBatch(batch: Waiting[]) {
    const e = this.engine;
    const results: CommandResult[] = [];
    const toWrite: Written[] = [];
    const counts = (): Counts => ({ commands: e.commandLog.length, trades: e.trades.length, ledger: e.ledger.length, events: e.events.length });
    for (const w of batch) {
      if (w.precheck && !e.hasRequest(w.cmd.accountId, w.cmd.requestKey)) {
        const code = w.precheck();
        if (code) {
          results.push({ ok: false, code } as CommandResult);
          continue;
        }
      }
      const before = counts();
      const result = e.execute(w.cmd);
      results.push(result);
      // replays and malformed requests change nothing and aren't logged
      if (e.commandLog.length !== before.commands) toWrite.push({ cmd: w.cmd, result, before, after: counts() });
    }

    if (toWrite.length) {
      try {
        await this.db.transaction((tx) => writeBatch(tx, e, toWrite, (p) => this.fault?.(p)));
        this.batchSizes.push(toWrite.length);
      } catch (err) {
        await this.reload();
        for (const w of batch) w.reject(err);
        return;
      }
    }
    batch.forEach((w, i) => w.resolve(results[i]!));
  }

  /** Rebuilds memory from the command log. */
  async reload(): Promise<void> {
    const fresh = new Engine(this.config);
    const { rows } = await this.db.query<{ command: Command }>("SELECT command FROM command_log ORDER BY id");
    for (const r of rows) fresh.execute(r.command);
    this.engine = fresh;
  }
}
