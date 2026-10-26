import { OrderBook } from "./book.js";
import {
  type Account,
  type Accepted,
  type Bundle,
  type CancelOrder,
  type Command,
  type CommandResult,
  type EngineConfig,
  type EngineEvent,
  type ExpireOrder,
  type Holding,
  type IssueCoins,
  type IssueUnits,
  type LedgerEntry,
  type Order,
  type PlaceOrder,
  type RejectCode,
  type Swap,
  type Trade,
  DEFAULT_CONFIG,
  TERMINAL_STATES,
} from "./types.js";

const MARKET_RE = /^[a-z][a-z0-9_]{0,48}_v[1-9][0-9]{0,4}$/;
const MAX_KEY_LEN = 128;
const MAX_BUNDLE_MARKETS = 6;

/** Distributive Omit so each union member keeps its own fields. */
type DistOmit<T, K extends PropertyKey> = T extends unknown ? Omit<T, K> : never;

interface RequestRecord {
  fingerprint: string;
  result: CommandResult;
}

/**
 * The matching engine. Applies commands one at a time and never touches the clock or
 * randomness, so replaying the command log rebuilds the exact same state.
 *
 * It trusts `accountId` (the caller already checked the token). Issuing coins/units and
 * expiring orders are server-only commands; never accept them from a client.
 */
export class Engine {
  readonly config: EngineConfig;
  readonly accounts = new Map<string, Account>();
  readonly orders = new Map<string, Order>();
  readonly books = new Map<string, OrderBook>();
  readonly trades: Trade[] = [];
  readonly ledger: LedgerEntry[] = [];
  readonly events: EngineEvent[] = [];
  /** Every command applied so far. Replay this to rebuild state. */
  readonly commandLog: Command[] = [];

  readonly issued = { coins: 0, units: new Map<string, number>() };

  private readonly rewardRefs = new Set<string>();
  private readonly swapIds = new Set<string>();
  private readonly requestLog = new Map<string, RequestRecord>();
  private nextSeq = 1;
  private nextEventId = 1;
  private nextLedgerId = 1;
  private nextOrderNum = 1;
  private nextTradeNum = 1;

  constructor(config: Partial<EngineConfig> = {}) {
    this.config = { ...DEFAULT_CONFIG, ...config };
    if (!Number.isInteger(this.config.feeBps) || this.config.feeBps < 0 || this.config.feeBps > 10_000) {
      throw new Error("feeBps must be an integer in 0..10000");
    }
    this.accounts.set(this.config.feeAccountId, newAccount(this.config.feeAccountId));
  }

  // --- entry point

  execute(cmd: Command): CommandResult {
    if (typeof cmd.requestKey !== "string" || cmd.requestKey.length === 0 || cmd.requestKey.length > MAX_KEY_LEN) {
      return { ok: false, code: "INVALID_REQUEST_KEY" };
    }
    if (typeof cmd.accountId !== "string" || cmd.accountId.length === 0) {
      return { ok: false, code: "INVALID_ACCOUNT" };
    }

    const logKey = `${cmd.accountId}\u0000${cmd.requestKey}`;
    const fingerprint = canonicalJson(cmd);
    const prior = this.requestLog.get(logKey);
    if (prior) {
      if (prior.fingerprint !== fingerprint) return { ok: false, code: "REQUEST_KEY_REUSED" };
      return { ...structuredClone(prior.result), replayed: true };
    }

    const result = this.apply(cmd);
    this.requestLog.set(logKey, { fingerprint, result: structuredClone(result) });
    this.commandLog.push(structuredClone(cmd));
    return result;
  }

  // --- read helpers

  /** Has this account already used this request key? */
  hasRequest(accountId: string, requestKey: string): boolean {
    return this.requestLog.has(`${accountId}\u0000${requestKey}`);
  }

  book(market: string): OrderBook {
    let b = this.books.get(market);
    if (!b) {
      b = new OrderBook(market);
      this.books.set(market, b);
    }
    return b;
  }

  holding(accountId: string, market: string): Holding {
    return this.accounts.get(accountId)?.units.get(market) ?? { owned: 0, reserved: 0 };
  }

  coins(accountId: string): Holding {
    return this.accounts.get(accountId)?.coins ?? { owned: 0, reserved: 0 };
  }

  // --- dispatch

  private apply(cmd: Command): CommandResult {
    if (cmd.accountId.startsWith("SYSTEM_")) return reject("INVALID_ACCOUNT");
    switch (cmd.type) {
      case "placeOrder":
        return this.placeOrder(cmd);
      case "cancelOrder":
        return this.endOrder(cmd, "canceled");
      case "expireOrder":
        return this.endOrder(cmd, "expired");
      case "issueCoins":
        return this.issueCoins(cmd);
      case "issueUnits":
        return this.issueUnits(cmd);
      case "swap":
        return this.swap(cmd);
      default:
        return reject("UNKNOWN_COMMAND");
    }
  }

  // --- issuance

  private issueCoins(cmd: IssueCoins): CommandResult {
    if (!isIntIn(cmd.amount, 1, this.config.maxIssue)) return reject("INVALID_AMOUNT");
    const refErr = this.checkRewardRef(cmd.rewardRef);
    if (refErr) return reject(refErr);

    const seq = this.nextSeq++;
    const acct = this.ensureAccount(cmd.accountId);
    acct.coins.owned += cmd.amount;
    this.issued.coins += cmd.amount;
    this.rewardRefs.add(cmd.rewardRef);
    this.addLedger(seq, cmd.accountId, cmd.amount, "issuance", null, cmd.rewardRef);
    this.emit({ seq, type: "CoinsIssued", accountId: cmd.accountId, amount: cmd.amount, rewardRef: cmd.rewardRef });
    return { ok: true, seq };
  }

  private issueUnits(cmd: IssueUnits): CommandResult {
    if (!isValidMarket(cmd.market)) return reject("INVALID_MARKET");
    if (!isIntIn(cmd.quantity, 1, this.config.maxQuantity)) return reject("INVALID_QUANTITY");
    const refErr = this.checkRewardRef(cmd.rewardRef);
    if (refErr) return reject(refErr);

    const seq = this.nextSeq++;
    const h = this.ensureHolding(this.ensureAccount(cmd.accountId), cmd.market);
    h.owned += cmd.quantity;
    this.issued.units.set(cmd.market, (this.issued.units.get(cmd.market) ?? 0) + cmd.quantity);
    this.rewardRefs.add(cmd.rewardRef);
    this.emit({
      seq,
      type: "UnitsIssued",
      accountId: cmd.accountId,
      market: cmd.market,
      quantity: cmd.quantity,
      rewardRef: cmd.rewardRef,
    });
    return { ok: true, seq };
  }

  private checkRewardRef(ref: unknown): RejectCode | null {
    if (typeof ref !== "string" || ref.length === 0 || ref.length > MAX_KEY_LEN) return "INVALID_REWARD_REF";
    if (this.rewardRefs.has(ref)) return "DUPLICATE_REWARD";
    return null;
  }

  // --- orders

  private placeOrder(cmd: PlaceOrder): CommandResult {
    // validate everything first so a rejection changes nothing
    if (!isValidMarket(cmd.market)) return reject("INVALID_MARKET");
    if (cmd.side !== "buy" && cmd.side !== "sell") return reject("INVALID_SIDE");
    if (!isIntIn(cmd.limitPrice, 1, this.config.maxPrice)) return reject("INVALID_PRICE");
    if (!isIntIn(cmd.quantity, 1, this.config.maxQuantity)) return reject("INVALID_QUANTITY");

    const acct = this.accounts.get(cmd.accountId);
    if (!acct) return reject("ACCOUNT_NOT_FOUND");

    if (cmd.side === "buy") {
      const cost = cmd.limitPrice * cmd.quantity;
      if (available(acct.coins) < cost) return reject("INSUFFICIENT_COINS");
    } else {
      const h = acct.units.get(cmd.market);
      if (!h || available(h) < cmd.quantity) return reject("INSUFFICIENT_UNITS");
    }

    const book = this.book(cmd.market);
    if (this.wouldSelfTrade(book, cmd)) return reject("SELF_TRADE");

    // accepted: reserve, then match. Nothing below can fail.
    const seq = this.nextSeq++;
    const order: Order = {
      id: `o${this.nextOrderNum++}`,
      seq,
      accountId: cmd.accountId,
      market: cmd.market,
      side: cmd.side,
      limitPrice: cmd.limitPrice,
      originalQty: cmd.quantity,
      remainingQty: cmd.quantity,
      state: "open",
      requestKey: cmd.requestKey,
    };
    this.orders.set(order.id, order);

    if (order.side === "buy") acct.coins.reserved += order.limitPrice * order.remainingQty;
    else this.ensureHolding(acct, order.market).reserved += order.remainingQty;

    this.emit({ seq, type: "OrderAccepted", order: { ...order } });

    const tradeIds = this.match(order, book, seq);

    if (order.remainingQty > 0) book.insert(order);

    return {
      ok: true,
      seq,
      orderId: order.id,
      orderState: order.state,
      filledQty: order.originalQty - order.remainingQty,
      remainingQty: order.remainingQty,
      tradeIds,
    } satisfies Accepted;
  }

  private wouldSelfTrade(book: OrderBook, cmd: PlaceOrder): boolean {
    if (cmd.side === "buy") {
      for (const ask of book.asks) {
        if (ask.limitPrice > cmd.limitPrice) break;
        if (ask.accountId === cmd.accountId) return true;
      }
    } else {
      for (const bid of book.bids) {
        if (bid.limitPrice < cmd.limitPrice) break;
        if (bid.accountId === cmd.accountId) return true;
      }
    }
    return false;
  }

  private match(incoming: Order, book: OrderBook, seq: number): string[] {
    const tradeIds: string[] = [];
    const opposite = incoming.side === "buy" ? book.asks : book.bids;

    while (incoming.remainingQty > 0 && opposite.length > 0) {
      const resting = opposite[0]!;
      const crosses =
        incoming.side === "buy"
          ? resting.limitPrice <= incoming.limitPrice
          : resting.limitPrice >= incoming.limitPrice;
      if (!crosses) break;

      const qty = Math.min(incoming.remainingQty, resting.remainingQty);
      const price = resting.limitPrice; // execute at the resting price
      const [buyOrder, sellOrder] = incoming.side === "buy" ? [incoming, resting] : [resting, incoming];
      tradeIds.push(this.settle(buyOrder, sellOrder, price, qty, seq));

      if (resting.remainingQty === 0) opposite.shift();
    }
    return tradeIds;
  }

  private settle(buy: Order, sell: Order, price: number, qty: number, seq: number): string {
    const buyer = this.accounts.get(buy.accountId)!;
    const seller = this.accounts.get(sell.accountId)!;
    const feeAcct = this.accounts.get(this.config.feeAccountId)!;

    const notional = price * qty;
    const fee = Math.floor((notional * this.config.feeBps) / 10_000);

    // buyer: release reservation at the buy order's own limit, pay the actual price
    buyer.coins.reserved -= buy.limitPrice * qty;
    buyer.coins.owned -= notional;
    this.ensureHolding(buyer, buy.market).owned += qty;

    // seller: release and hand over units, receive proceeds minus fee
    const sh = seller.units.get(sell.market)!;
    sh.reserved -= qty;
    sh.owned -= qty;
    seller.coins.owned += notional - fee;
    feeAcct.coins.owned += fee;

    for (const o of [buy, sell]) {
      o.remainingQty -= qty;
      o.state = o.remainingQty === 0 ? "filled" : "partially_filled";
    }

    const trade: Trade = {
      id: `t${this.nextTradeNum++}`,
      seq,
      market: buy.market,
      buyOrderId: buy.id,
      sellOrderId: sell.id,
      buyerId: buyer.id,
      sellerId: seller.id,
      price,
      quantity: qty,
      fee,
    };
    this.trades.push(trade);
    this.addLedger(seq, buyer.id, -notional, "trade_buyer", trade.id, null);
    this.addLedger(seq, seller.id, notional - fee, "trade_seller", trade.id, null);
    this.addLedger(seq, feeAcct.id, fee, "trade_fee", trade.id, null);
    this.emit({ seq, type: "TradeExecuted", trade: { ...trade } });
    return trade.id;
  }

  private endOrder(cmd: CancelOrder | ExpireOrder, endState: "canceled" | "expired"): CommandResult {
    const order = this.orders.get(cmd.orderId);
    // Another account's order looks exactly like a missing one.
    if (!order || order.accountId !== cmd.accountId) return reject("ORDER_NOT_FOUND");
    if (TERMINAL_STATES.has(order.state)) return reject("ORDER_NOT_OPEN");

    const seq = this.nextSeq++;
    const acct = this.accounts.get(order.accountId)!;
    const released = order.remainingQty;
    if (order.side === "buy") acct.coins.reserved -= order.limitPrice * released;
    else acct.units.get(order.market)!.reserved -= released;

    this.book(order.market).remove(order);
    order.state = endState;

    this.emit({
      seq,
      type: endState === "canceled" ? "OrderCanceled" : "OrderExpired",
      orderId: order.id,
      releasedQty: released,
    });
    return { ok: true, seq, orderId: order.id, orderState: endState, releasedQty: released };
  }

  // --- swaps

  /** Has this swap already settled? */
  hasSwap(swapId: string): boolean {
    return this.swapIds.has(swapId);
  }

  private swap(cmd: Swap): CommandResult {
    const other = cmd.counterpartyId;
    if (typeof cmd.swapId !== "string" || cmd.swapId.length === 0 || cmd.swapId.length > MAX_KEY_LEN) return reject("INVALID_SWAP");
    if (typeof other !== "string" || other.length === 0 || other === cmd.accountId || other.startsWith("SYSTEM_")) {
      return reject("INVALID_SWAP");
    }
    if (!this.validBundle(cmd.give) || !this.validBundle(cmd.get)) return reject("INVALID_SWAP");
    if (isEmpty(cmd.give) && isEmpty(cmd.get)) return reject("INVALID_SWAP");
    if (this.swapIds.has(cmd.swapId)) return reject("DUPLICATE_SWAP");

    const me = this.accounts.get(cmd.accountId);
    const them = this.accounts.get(other);
    if (!me || !them) return reject("ACCOUNT_NOT_FOUND");
    const mine = canCover(me, cmd.give);
    if (mine) return reject(mine);
    if (canCover(them, cmd.get)) return reject("COUNTERPARTY_INSUFFICIENT");

    // checked, now move everything. Nothing below can fail.
    const seq = this.nextSeq++;
    this.move(me, them, cmd.give);
    this.move(them, me, cmd.get);
    const net = cmd.get.coins - cmd.give.coins;
    if (net !== 0) {
      this.addLedger(seq, me.id, net, "swap", null, null, cmd.swapId);
      this.addLedger(seq, them.id, -net, "swap", null, null, cmd.swapId);
    }
    this.swapIds.add(cmd.swapId);
    this.emit({
      seq,
      type: "SwapSettled",
      swapId: cmd.swapId,
      accountId: me.id,
      counterpartyId: them.id,
      give: structuredClone(cmd.give),
      get: structuredClone(cmd.get),
    });
    return { ok: true, seq };
  }

  private validBundle(b: unknown): b is Bundle {
    if (!b || typeof b !== "object") return false;
    const { coins, units } = b as Bundle;
    if (!isIntIn(coins, 0, this.config.maxIssue)) return false;
    if (!units || typeof units !== "object" || Array.isArray(units)) return false;
    const markets = Object.keys(units);
    if (markets.length > MAX_BUNDLE_MARKETS) return false;
    return markets.every((m) => isValidMarket(m) && isIntIn(units[m], 1, this.config.maxQuantity));
  }

  private move(from: Account, to: Account, b: Bundle): void {
    from.coins.owned -= b.coins;
    to.coins.owned += b.coins;
    for (const [m, q] of Object.entries(b.units)) {
      this.ensureHolding(from, m).owned -= q;
      this.ensureHolding(to, m).owned += q;
    }
  }

  // --- internals

  private ensureAccount(id: string): Account {
    let a = this.accounts.get(id);
    if (!a) {
      a = newAccount(id);
      this.accounts.set(id, a);
    }
    return a;
  }

  private ensureHolding(acct: Account, market: string): Holding {
    let h = acct.units.get(market);
    if (!h) {
      h = { owned: 0, reserved: 0 };
      acct.units.set(market, h);
    }
    return h;
  }

  private addLedger(
    seq: number,
    accountId: string,
    delta: number,
    reason: LedgerEntry["reason"],
    tradeId: string | null,
    rewardRef: string | null,
    swapId: string | null = null,
  ): void {
    this.ledger.push({ id: this.nextLedgerId++, seq, accountId, delta, reason, tradeId, rewardRef, swapId });
  }

  private emit(e: DistOmit<EngineEvent, "eventId">): void {
    this.events.push({ ...e, eventId: this.nextEventId++ } as EngineEvent);
  }
}

// --- helpers

function newAccount(id: string): Account {
  return { id, coins: { owned: 0, reserved: 0 }, units: new Map() };
}

function available(h: Holding): number {
  return h.owned - h.reserved;
}

function isEmpty(b: Bundle): boolean {
  return b.coins === 0 && Object.keys(b.units).length === 0;
}

/** Can this account hand over the bundle from what isn't locked in orders? */
function canCover(a: Account, b: Bundle): "INSUFFICIENT_COINS" | "INSUFFICIENT_UNITS" | null {
  if (available(a.coins) < b.coins) return "INSUFFICIENT_COINS";
  for (const [m, q] of Object.entries(b.units)) {
    const h = a.units.get(m);
    if (!h || available(h) < q) return "INSUFFICIENT_UNITS";
  }
  return null;
}

function reject(code: RejectCode): CommandResult {
  return { ok: false, code };
}

function isIntIn(v: unknown, min: number, max: number): v is number {
  return typeof v === "number" && Number.isSafeInteger(v) && v >= min && v <= max;
}

export function isValidMarket(m: unknown): m is string {
  return typeof m === "string" && MARKET_RE.test(m);
}

/** JSON with sorted keys, so the same command always serializes the same way. */
export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(",")}]`;
  const obj = value as Record<string, unknown>;
  return `{${Object.keys(obj)
    .sort()
    .filter((k) => obj[k] !== undefined)
    .map((k) => `${JSON.stringify(k)}:${canonicalJson(obj[k])}`)
    .join(",")}}`;
}
