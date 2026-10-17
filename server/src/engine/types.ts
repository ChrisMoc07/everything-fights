// Core types for the Everything Fights exchange engine.
// All money and quantities are safe integers. See docs/matching-rules.md.

export type Side = "buy" | "sell";

export type OrderState =
  | "open"
  | "partially_filled"
  | "filled"
  | "canceled"
  | "expired";

export const TERMINAL_STATES: ReadonlySet<OrderState> = new Set([
  "filled",
  "canceled",
  "expired",
]);

/** owned = total held (including reserved); reserved = locked by open orders. */
export interface Holding {
  owned: number;
  reserved: number;
}

export interface Account {
  id: string;
  coins: Holding;
  units: Map<string, Holding>; // market -> holding
}

export interface Order {
  id: string;
  seq: number; // sequence at acceptance; time priority
  accountId: string;
  market: string;
  side: Side;
  limitPrice: number;
  originalQty: number;
  remainingQty: number;
  state: OrderState;
  requestKey: string;
}

export interface Trade {
  id: string;
  seq: number;
  market: string;
  buyOrderId: string;
  sellOrderId: string;
  buyerId: string;
  sellerId: string;
  price: number;
  quantity: number;
  fee: number;
}

export type LedgerReason = "issuance" | "trade_buyer" | "trade_seller" | "trade_fee";

export interface LedgerEntry {
  id: number;
  seq: number;
  accountId: string;
  delta: number; // signed coin movement
  reason: LedgerReason;
  tradeId: string | null;
  rewardRef: string | null;
}

export type EngineEvent =
  | { eventId: number; seq: number; type: "OrderAccepted"; order: Order }
  | { eventId: number; seq: number; type: "TradeExecuted"; trade: Trade }
  | { eventId: number; seq: number; type: "OrderCanceled"; orderId: string; releasedQty: number }
  | { eventId: number; seq: number; type: "OrderExpired"; orderId: string; releasedQty: number }
  | { eventId: number; seq: number; type: "CoinsIssued"; accountId: string; amount: number; rewardRef: string }
  | { eventId: number; seq: number; type: "UnitsIssued"; accountId: string; market: string; quantity: number; rewardRef: string };

// ---------- Commands ----------

interface Base {
  accountId: string;
  requestKey: string;
}

export interface PlaceOrder extends Base {
  type: "placeOrder";
  market: string;
  side: Side;
  limitPrice: number;
  quantity: number;
}

export interface CancelOrder extends Base {
  type: "cancelOrder";
  orderId: string;
}

export interface ExpireOrder extends Base {
  type: "expireOrder";
  orderId: string;
}

export interface IssueCoins extends Base {
  type: "issueCoins";
  amount: number;
  rewardRef: string;
}

export interface IssueUnits extends Base {
  type: "issueUnits";
  market: string;
  quantity: number;
  rewardRef: string;
}

export type Command = PlaceOrder | CancelOrder | ExpireOrder | IssueCoins | IssueUnits;

// ---------- Results ----------

export type RejectCode =
  | "INVALID_REQUEST_KEY"
  | "REQUEST_KEY_REUSED"
  | "INVALID_ACCOUNT"
  | "ACCOUNT_NOT_FOUND"
  | "INVALID_MARKET"
  | "INVALID_SIDE"
  | "INVALID_PRICE"
  | "INVALID_QUANTITY"
  | "INVALID_AMOUNT"
  | "INVALID_REWARD_REF"
  | "DUPLICATE_REWARD"
  | "INSUFFICIENT_COINS"
  | "INSUFFICIENT_UNITS"
  | "SELF_TRADE"
  | "ORDER_NOT_FOUND"
  | "ORDER_NOT_OPEN"
  | "UNKNOWN_COMMAND";

export interface Rejected {
  ok: false;
  code: RejectCode;
  replayed?: boolean;
}

export interface Accepted {
  ok: true;
  seq: number;
  orderId?: string;
  orderState?: OrderState;
  filledQty?: number;
  remainingQty?: number;
  tradeIds?: string[];
  releasedQty?: number;
  replayed?: boolean;
}

export type CommandResult = Accepted | Rejected;

export interface EngineConfig {
  maxPrice: number;
  maxQuantity: number;
  maxIssue: number;
  feeBps: number; // seller-paid fee, basis points of notional
  feeAccountId: string;
}

export const DEFAULT_CONFIG: EngineConfig = {
  maxPrice: 1_000_000,
  maxQuantity: 10_000,
  maxIssue: 1_000_000_000,
  feeBps: 0,
  feeAccountId: "SYSTEM_FEES",
};
