import type { Engine } from "./engine.js";
import { TERMINAL_STATES } from "./types.js";

// Every invariant from docs/matching-rules.md section 7. Returns what's broken; empty means fine.
// Tests run it after every command.
export function checkInvariants(engine: Engine): string[] {
  const v: string[] = [];

  // 1. 0 <= reserved <= owned, everywhere
  for (const a of engine.accounts.values()) {
    if (!(a.coins.reserved >= 0 && a.coins.reserved <= a.coins.owned)) {
      v.push(`coins out of range for ${a.id}: owned=${a.coins.owned} reserved=${a.coins.reserved}`);
    }
    for (const [m, h] of a.units) {
      if (!(h.reserved >= 0 && h.reserved <= h.owned)) {
        v.push(`units out of range for ${a.id}/${m}: owned=${h.owned} reserved=${h.reserved}`);
      }
    }
  }

  // 2. coin supply conserved
  let coinTotal = 0;
  for (const a of engine.accounts.values()) coinTotal += a.coins.owned;
  if (coinTotal !== engine.issued.coins) v.push(`coin supply ${coinTotal} != issued ${engine.issued.coins}`);

  // 3. unit supply conserved per market
  const unitTotals = new Map<string, number>();
  for (const a of engine.accounts.values()) {
    for (const [m, h] of a.units) unitTotals.set(m, (unitTotals.get(m) ?? 0) + h.owned);
  }
  const markets = new Set([...unitTotals.keys(), ...engine.issued.units.keys()]);
  for (const m of markets) {
    const held = unitTotals.get(m) ?? 0;
    const issued = engine.issued.units.get(m) ?? 0;
    if (held !== issued) v.push(`unit supply ${m}: held ${held} != issued ${issued}`);
  }

  // 4 & 5. reservations equal what open orders lock
  const expectCoins = new Map<string, number>();
  const expectUnits = new Map<string, number>();
  for (const o of engine.orders.values()) {
    if (TERMINAL_STATES.has(o.state)) {
      if (o.state === "filled" && o.remainingQty !== 0) v.push(`filled order ${o.id} has remaining ${o.remainingQty}`);
      continue;
    }
    if (o.remainingQty <= 0) v.push(`open order ${o.id} has remaining ${o.remainingQty}`);
    if (o.side === "buy") {
      expectCoins.set(o.accountId, (expectCoins.get(o.accountId) ?? 0) + o.limitPrice * o.remainingQty);
    } else {
      const k = `${o.accountId}\u0000${o.market}`;
      expectUnits.set(k, (expectUnits.get(k) ?? 0) + o.remainingQty);
    }
  }
  for (const a of engine.accounts.values()) {
    const exp = expectCoins.get(a.id) ?? 0;
    if (a.coins.reserved !== exp) v.push(`coin reservation ${a.id}: ${a.coins.reserved} != open buys ${exp}`);
    for (const [m, h] of a.units) {
      const e = expectUnits.get(`${a.id}\u0000${m}`) ?? 0;
      if (h.reserved !== e) v.push(`unit reservation ${a.id}/${m}: ${h.reserved} != open sells ${e}`);
    }
  }

  // 6. books: not crossed, sorted, and exactly the open orders
  const onBook = new Set<string>();
  for (const [m, book] of engine.books) {
    const bid = book.bestBid();
    const ask = book.bestAsk();
    if (bid && ask && bid.limitPrice >= ask.limitPrice) {
      v.push(`book ${m} crossed: bid ${bid.limitPrice} >= ask ${ask.limitPrice}`);
    }
    for (let i = 1; i < book.bids.length; i++) {
      const a = book.bids[i - 1]!;
      const b = book.bids[i]!;
      if (a.limitPrice < b.limitPrice || (a.limitPrice === b.limitPrice && a.seq > b.seq)) {
        v.push(`book ${m} bids out of priority order at ${i}`);
      }
    }
    for (let i = 1; i < book.asks.length; i++) {
      const a = book.asks[i - 1]!;
      const b = book.asks[i]!;
      if (a.limitPrice > b.limitPrice || (a.limitPrice === b.limitPrice && a.seq > b.seq)) {
        v.push(`book ${m} asks out of priority order at ${i}`);
      }
    }
    for (const o of [...book.bids, ...book.asks]) {
      if (o.market !== m) v.push(`order ${o.id} on wrong book ${m}`);
      if (TERMINAL_STATES.has(o.state)) v.push(`terminal order ${o.id} still on book`);
      if (onBook.has(o.id)) v.push(`order ${o.id} on book twice`);
      onBook.add(o.id);
    }
  }
  for (const o of engine.orders.values()) {
    if (!TERMINAL_STATES.has(o.state) && !onBook.has(o.id)) v.push(`open order ${o.id} missing from book`);
  }

  // 7. ledger: each trade balances to zero, and ledger total matches issuance
  const perTrade = new Map<string, number>();
  const perSwap = new Map<string, number>();
  let ledgerTotal = 0;
  for (const e of engine.ledger) {
    ledgerTotal += e.delta;
    if (e.tradeId) perTrade.set(e.tradeId, (perTrade.get(e.tradeId) ?? 0) + e.delta);
    if (e.swapId) perSwap.set(e.swapId, (perSwap.get(e.swapId) ?? 0) + e.delta);
  }
  for (const [t, sum] of perTrade) if (sum !== 0) v.push(`trade ${t} ledger sums to ${sum}`);
  for (const [t, sum] of perSwap) if (sum !== 0) v.push(`swap ${t} ledger sums to ${sum}`);
  if (ledgerTotal !== engine.issued.coins) v.push(`ledger total ${ledgerTotal} != issued ${engine.issued.coins}`);

  // ledger replays to the same balances
  const fromLedger = new Map<string, number>();
  for (const e of engine.ledger) fromLedger.set(e.accountId, (fromLedger.get(e.accountId) ?? 0) + e.delta);
  for (const a of engine.accounts.values()) {
    if ((fromLedger.get(a.id) ?? 0) !== a.coins.owned) v.push(`ledger balance mismatch for ${a.id}`);
  }

  return v;
}

/** Engine state as plain data, for comparing two engines (e.g. after a replay). */
export function snapshot(engine: Engine): unknown {
  const sortEntries = <T>(m: Map<string, T>) => [...m.entries()].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  return {
    accounts: sortEntries(engine.accounts).map(([id, a]) => ({
      id,
      coins: { ...a.coins },
      units: sortEntries(a.units).map(([m, h]) => [m, { ...h }]),
    })),
    orders: sortEntries(engine.orders).map(([, o]) => ({ ...o })),
    books: sortEntries(engine.books).map(([m, b]) => ({
      market: m,
      bids: b.bids.map((o) => o.id),
      asks: b.asks.map((o) => o.id),
    })),
    trades: engine.trades.map((t) => ({ ...t })),
    ledger: engine.ledger.map((e) => ({ ...e })),
    events: engine.events.map((e) => structuredClone(e)),
    issued: { coins: engine.issued.coins, units: sortEntries(engine.issued.units) },
  };
}
