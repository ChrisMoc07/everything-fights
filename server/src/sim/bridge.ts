/**
 * Engine bridge for the Python market simulator.
 *
 * The simulator must use the exact matching rules the live exchange uses, so instead of
 * re-implementing them in Python it drives this process: one JSON request per line on stdin,
 * one JSON response per line on stdout.
 *
 *   {"op":"reset","config":{"feeBps":200}}           -> {"ok":true}
 *   {"op":"exec","cmds":[Command...],"depth":5}      -> {"results":[...],"trades":[...],"books":{...}}
 *   {"op":"accounts","ids":["mm"]}                   -> {"accounts":{"mm":{coins,units,orders}}}
 *   {"op":"check"}                                   -> {"violations":[...]}
 *   {"op":"stats"}                                   -> {"commands":n,"trades":n,"orders":n}
 *
 * Commands are the engine's own Command objects (docs/matching-rules.md).
 */
import { createInterface } from "node:readline";
import { type Command, Engine, type EngineConfig, checkInvariants } from "../engine/index.js";

type Level = [price: number, quantity: number];

let engine = new Engine();
let tradeCursor = 0;

function levels(orders: { limitPrice: number; remainingQty: number }[], depth: number): Level[] {
  const out: Level[] = [];
  for (const o of orders) {
    const last = out.at(-1);
    if (last && last[0] === o.limitPrice) last[1] += o.remainingQty;
    else {
      if (out.length === depth) break;
      out.push([o.limitPrice, o.remainingQty]);
    }
  }
  return out;
}

function handle(req: { op: string; [k: string]: unknown }): unknown {
  switch (req.op) {
    case "reset":
      engine = new Engine((req.config as Partial<EngineConfig>) ?? {});
      tradeCursor = 0;
      return { ok: true };

    case "exec": {
      const cmds = (req.cmds as Command[]) ?? [];
      const results = cmds.map((c) => {
        const r = engine.execute(c);
        return r.ok
          ? { ok: true, orderId: r.orderId, state: r.orderState, filled: r.filledQty, remaining: r.remainingQty, released: r.releasedQty }
          : { ok: false, code: r.code };
      });
      const trades = engine.trades.slice(tradeCursor).map((t) => ({
        id: t.id,
        seq: t.seq,
        market: t.market,
        price: t.price,
        qty: t.quantity,
        fee: t.fee,
        buyer: t.buyerId,
        seller: t.sellerId,
        buyOrder: t.buyOrderId,
        sellOrder: t.sellOrderId,
      }));
      tradeCursor = engine.trades.length;
      const depth = Number(req.depth ?? 5);
      const books: Record<string, { b: Level[]; a: Level[] }> = {};
      for (const [m, b] of engine.books) books[m] = { b: levels(b.bids, depth), a: levels(b.asks, depth) };
      return { results, trades, books };
    }

    case "accounts": {
      const out: Record<string, unknown> = {};
      for (const id of (req.ids as string[]) ?? []) {
        const a = engine.accounts.get(id);
        const orders = [];
        // Live orders are exactly the ones resting on a book (scanning books stays fast as history grows).
        for (const b of engine.books.values()) {
          for (const o of [...b.bids, ...b.asks]) {
            if (o.accountId === id) {
              orders.push({ id: o.id, market: o.market, side: o.side, price: o.limitPrice, remaining: o.remainingQty, seq: o.seq });
            }
          }
        }
        out[id] = {
          coins: a ? [a.coins.owned, a.coins.reserved] : [0, 0],
          units: a ? Object.fromEntries([...a.units].map(([m, h]) => [m, [h.owned, h.reserved]])) : {},
          orders,
        };
      }
      return { accounts: out };
    }

    case "check":
      return { violations: checkInvariants(engine) };

    case "stats":
      return { commands: engine.commandLog.length, trades: engine.trades.length, orders: engine.orders.size };

    default:
      return { error: `unknown op ${req.op}` };
  }
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on("line", (line) => {
  if (!line.trim()) return;
  let out: unknown;
  try {
    out = handle(JSON.parse(line));
  } catch (err) {
    out = { error: (err as Error).message };
  }
  process.stdout.write(`${JSON.stringify(out)}\n`);
});
