# Everything Fights Exchange: Matching Rules (v1)

Status: draft spec for the exchange core. The engine in `server/src/engine` implements
exactly these rules, and `server/test` checks them. If code and spec disagree, that is a bug
in one of them; fix it and add a test.

## 1. Units

| Thing | Representation |
| --- | --- |
| Coins | Non-negative safe integer. No fractions, no floating point. |
| Price | Integer coins per unit, `1 ..= MAX_PRICE` (default 1,000,000). |
| Quantity | Integer units, `1 ..= MAX_QTY` (default 10,000). |
| Market | `<fighterType>_v<gameplayVersion>`, e.g. `cactus_v1`. Different versions never share a market. |
| Sequence | Server-assigned, strictly increasing integer. The only notion of "time" the engine uses. |

The engine never reads a wall clock. Everything is a function of the ordered command log,
so replaying the same log always produces the same state.

## 2. Balances

Every account has, per market and for coins:

- `owned` (or `balance` for coins): total held, including reserved.
- `reserved`: the part locked by open orders.
- available = owned − reserved.

Invariant: `0 <= reserved <= owned` at all times.

## 3. Commands

Every command carries an `accountId` and a client `requestKey`.

| Command | Effect |
| --- | --- |
| `issueCoins` | Creates coins for a player. Requires a unique `rewardRef`. Admin/server only. |
| `issueUnits` | Creates fighter units for a player in one market. Unique `rewardRef`. Server only. |
| `placeOrder` | Limit order: side, market, limit price, quantity. |
| `cancelOrder` | Cancels the unfilled remainder of the caller's own open order. |
| `expireOrder` | Same as cancel but ends in state `expired`; issued by the server's expiry job. |

### Request keys (safe retries)

- A request key is scoped to its account.
- Same key + identical command content → the recorded result is returned. Nothing changes.
- Same key + different content → rejected with `REQUEST_KEY_REUSED`.
- Rejected commands are recorded too, so a retry of a rejected request gets the same rejection.

## 4. Order acceptance

A `placeOrder` is rejected (and nothing changes) if:

1. Price or quantity is not an integer in range → `INVALID_PRICE` / `INVALID_QUANTITY`.
2. Market name is malformed → `INVALID_MARKET`.
3. Buy: available coins < `limitPrice × quantity` → `INSUFFICIENT_COINS`.
4. Sell: available units < `quantity` → `INSUFFICIENT_UNITS`.
5. Self-trade: the account has a resting order on the opposite side whose price crosses the
   new order's limit → `SELF_TRADE`. (Conservative: we reject even if other orders would fill
   first. Simple to explain and to test.)

On acceptance the order gets the next sequence number and its reservation is taken:

- Buy reserves `limitPrice × quantity` coins.
- Sell reserves `quantity` units.

Fees are paid by the seller out of proceeds, so a buy reservation never needs to cover a fee.

## 5. Matching

Price-time priority:

- An incoming buy matches resting sells with `price <= limit`, lowest price first,
  then lowest sequence first.
- An incoming sell matches resting buys with `price >= limit`, highest price first,
  then lowest sequence first.
- **Each fill executes at the resting order's price.**
- Matching continues until the incoming order is filled or no resting order crosses.
- Any unfilled remainder rests on the book.

The book is never crossed after a command: best bid < best ask whenever both exist.

### Settlement of one fill (quantity `q`, price `p`)

```
notional = p × q
fee      = floor(notional × feeBps / 10000)

buyer.coins.reserved -= buyOrder.limitPrice × q
buyer.coins.balance  -= notional
buyer.units.owned    += q

seller.units.reserved -= q
seller.units.owned    -= q
seller.coins.balance  += notional − fee

SYSTEM_FEES.coins.balance += fee
```

When the buyer was the incoming order and `p < limit`, the difference `(limit − p) × q`
stays in the buyer's balance but is no longer reserved: excess funds are released
automatically.

Each fill appends one trade record and three balanced coin ledger entries
(buyer −notional, seller +notional−fee, fees +fee) that sum to zero.

## 6. Order states

```
open ──fill──> partially_filled ──fill──> filled
  │                   │
  ├──cancel/expire────┴──> canceled | expired
```

- `filled`, `canceled`, `expired` are terminal.
- Cancelling a terminal order → `ORDER_NOT_OPEN`. This is how a cancel that "races" a fill
  is resolved: whichever the sequencer applies first wins; the loser is rejected or cancels
  only what is left.
- Cancelling another account's order → `ORDER_NOT_FOUND` (we do not reveal that it exists).
- Cancel releases only the unfilled remainder: `limitPrice × remaining` coins or
  `remaining` units.

## 7. Supply invariants (checked after every command in tests)

1. For every account: `0 <= reserved <= owned`.
2. Sum of all coin balances (including system accounts) = total coins issued.
3. For every market: sum of `owned` = total units issued in that market.
4. Coin reserved for an account = Σ over its open buy orders of `limitPrice × remaining`.
5. Units reserved for an account in a market = Σ over its open sells of `remaining`.
6. The book is not crossed, and contains exactly the orders in state open / partially_filled.
7. Every trade's ledger entries sum to zero.

## 8. Events (for the outbox)

Each accepted command emits events with a globally increasing `eventId`:
`OrderAccepted`, `TradeExecuted`, `OrderCanceled`, `OrderExpired`, `CoinsIssued`,
`UnitsIssued`. Consumers deduplicate by `eventId`; delivery may repeat.
