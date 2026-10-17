# Market simulation: question, model and protocol

Written before running the study. The code in `sim/` implements exactly this; anything changed
after seeing results is listed under "Changes after results" at the end.

## Question

Can an inventory-aware market maker improve players' access to fighters in a small game economy,
without taking excessive inventory risk and without making collections less affordable?

This is a market-microstructure study of a simulated game economy. It says nothing about
profitability in real securities markets, and simulated results are evidence about the model's
assumptions, not proof of how real players behave.

## Model

**Matching.** Every order, cancel and issuance goes through the production TypeScript engine
(`server/src/engine`) via `server/src/sim/bridge.ts`. Price-time priority, resting-price execution,
partial fills, reservations, self-trade rejection and the seller-paid fee are the live rules.

**Time.** One-minute ticks over 3 days. Player activity follows a daily cycle (peak 4pm, 30% at 4am).
Orders reach the exchange after a human reaction delay (geometric, mean 3 minutes) or 1 minute for
the market maker. Agents decide only from what was visible when they decided.

**Markets.** Six fighter types (catalog value in coins / share of discoveries / share of demand):

| Type | Tier | Catalog | Discovery | Demand |
| --- | --- | --- | --- | --- |
| pebble_v1 | common | 8 | 25% | 12% |
| mug_v1 | common | 12 | 25% | 13% |
| cactus_v1 | uncommon | 30 | 25% | 25% |
| guitar_v1 | rare | 75 | 15% | 25% |
| telescope_v1 | epic | 180 | 8% | 17% |
| flytrap_v1 | legendary | 450 | 2% | 8% |

Commons are over-supplied and rares are scarce, by design.

**Players.**
- *Explorers* (30) receive fighters from scans (14 per explorer per day). They keep one of each type
  and list duplicates at 1.15–1.6× their estimate (half private value, half last trade), cut the price
  7% at intervals down to a floor of 0.6×, and sell into any bid at or above max(floor, 0.85× ask).
- *Collectors* (22 per day) arrive with coins and 3–5 target types, each with a private value
  (catalog × lognormal). They take any ask at or below their value; otherwise they bid, raising the bid
  from 55% to 95% of value as their deadline (0.75–2 days) approaches, then give up.
- *Impatient buyers* (70 per day) want one type now: they take the best ask if it is at or below their
  value within 20 minutes, otherwise they leave.

**Exogenous inputs** (arrivals, coins, targets, values, deadlines, scan results) are generated from
their own random streams before the run starts, so every condition with the same seed faces the same
players and the same discoveries. Agents' own random choices use per-agent streams, and the order of
simultaneous batches depends only on who sent them, so adding a market maker does not reshuffle
anyone else.

## Market-maker conditions

All start with 15,000 coins and no inventory, quote integer prices, never exceed a per-market
inventory limit (12% of capital at catalog value), never bid more coins than they hold, and don't quote
a market whose reference is unusable.

- **No market maker.**
- **Fixed spread.** Bid at ref×(1−h), ask at ref×(1+h), fixed size 2.
- **Inventory-aware.** Quote center moves down as inventory rises above a target (one third of the
  limit) and up below it: center = ref×(1 − k·x), x = (q − target)/limit. The spread widens with recent
  trade volatility. Bids shrink when long. If liquidation equity falls more than 20% of capital below
  its peak, it switches to reduce-only (asks only) for the rest of the run.

**Reference prices** (tuned as a setting): `ewma` of trade prices (4-hour half-life), `last` trade,
`mid` of the best bid and ask excluding the market maker's own quotes (falls back to the EWMA when
one-sided). Before any trade the documented initial reference is the catalog value. A reference that
hasn't updated for 24 hours is treated as stale.

## Metrics (denominators fixed in advance)

| Metric | Definition |
| --- | --- |
| Collector completion | collectors who own all targets before their deadline / collectors whose deadline is inside the run |
| Impatient fill | impatient buyers who got their fighter / impatient buyers whose window ended inside the run |
| Buyer access W | (collector completion + impatient fill) / 2 |
| Player price index | Σ(price ÷ catalog value × units) / units bought by collectors and impatient buyers. Normalizing by catalog value separates price changes from the mix of types bought |
| Unfilled demand | impatient buyers who left without buying + collector target units not obtained |
| Explorer sell-through | units explorers sold / duplicates they received |
| Two-sided time | share of 5-minute samples with both a bid and an ask, averaged over markets. One-sided books count as missing liquidity, never as a zero spread |
| Relative spread | (ask − bid) / mid, median over two-sided samples |
| Depth | units within ±10% of mid, mean over two-sided samples |
| Trade volatility | std of log returns between consecutive trades, per market with ≥10 trades, averaged |
| MM P&L, mark-to-last | final cash + inventory at last trade prices − starting capital |
| MM P&L, liquidation | final cash + coins raised by selling all inventory into other players' visible bids (after fees) − capital. Units beyond visible depth count as zero |
| MM realized P&L | average-cost realized gains on sales, minus fees |
| MM max drawdown | largest fall of liquidation equity from its running peak, as a share of capital |
| Limit breaches | minutes with inventory above the per-market limit (should be 0) |

## Protocol

1. **Tune** on seeds 0–9: 9 fixed-spread settings (h ∈ {0.05, 0.10, 0.20} × reference ∈ {ewma, mid,
   last}) and 18 inventory-aware settings (h ∈ {0.05, 0.10, 0.20} × k ∈ {0.15, 0.35, 0.60} ×
   reference ∈ {ewma, mid}). Both strategies get the same tuning effort.
2. **Objective:** maximize W subject to median mark-to-last P&L ≥ 0 and 90th-percentile max
   drawdown ≤ 25% of capital. If nothing meets the limits, choose the smallest violation and say the
   strategy is not viable under those limits.
3. **Validate** the top 3 of each strategy on seeds 100–109; keep the best of each.
4. **Test** no-MM, fixed and inventory-aware on seeds 1000–1039, never used for any choice. Compare
   each to no-MM on identical seeds (paired differences) with 95% bootstrap intervals.
5. **Stress** the three chosen conditions on seeds 2000–2015 in: thin market (half the players), 5%
   fee, slow players (10-minute reactions), a demand shock (guitar values ×2.5 from day 1), and a
   supply flood (telescope discoveries ×6 for half a day).

Every run records its configuration, seed and a hash of the engine and simulator source
(`manifest.json`), so any number in the report can be reproduced.

## Known limitations

- Player behavior is rule-based, not learned from real players.
- One market maker; no competition between liquidity providers.
- No cross-market effects (buying a guitar doesn't change cactus demand).
- The liquidation mark is deliberately harsh: it values inventory beyond visible bids at zero.

## Changes after results

No change to the model, metrics, settings grid, seeds or objective. Report presentation only: added a
paired inventory-aware vs fixed-spread table, a validation-vs-test note, and a sentence on drawdown
size; all generated from the saved results.
