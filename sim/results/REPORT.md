# Market-maker study: results

Simulated economy, 40 test seeds never used for tuning, 690 runs in total. All matching runs through the production exchange engine. Question, model and metric definitions: [docs/sim-protocol.md](../docs/sim-protocol.md).

## Answer

Chosen settings: **fixed(h=0.2,ref=mid)** and **inventory(h=0.2,k=0.35,ref=mid)** (picked on tuning and validation seeds).

- **Fixed spread** vs no market maker: collector completion -0.6 pts [-1.5, +0.4] (no clear change), impatient buyers served -0.2 pts [-0.4, +0.1] (no clear change), price players paid +1.7 pts [+1.5, +2.0] of catalog value (worse for buyers), time with a two-sided book +31.4 pts [+29.8, +33.0]. Market-maker median P&L -12 coins at last prices, -565 if liquidated; median max drawdown 4% of capital.
- **Inventory-aware** vs no market maker: collector completion -0.6 pts [-1.6, +0.5] (no clear change), impatient buyers served -0.7 pts [-1.0, -0.4] (worse), price players paid +2.0 pts [+1.7, +2.3] of catalog value (worse for buyers), time with a two-sided book +32.0 pts [+30.3, +33.7]. Market-maker median P&L -95 coins at last prices, -735 if liquidated; median max drawdown 5% of capital.

**Not viable under the risk limits:** no fixed spread setting met both limits (median P&L ≥ 0 and 90th-percentile drawdown ≤ 25%) on validation seeds; the closest one was used.

![Change vs no market maker](figures/1_access_vs_no_mm.png)

## Test results

Means over test seeds (paired differences use the same seeds, so every condition faced identical players).

| Metric | No market maker | Fixed spread | Inventory-aware |
| --- | --- | --- | --- |
| Collector completion | 47% | 46% | 46% |
| Impatient buyers served | 68% | 68% | 67% |
| Price paid ÷ catalog value | 0.72 | 0.74 | 0.74 |
| Unfilled demand (units) | 90.3 | 90.8 | 92.2 |
| Explorer duplicates sold | 35% | 43% | 42% |
| Time with bid and ask | 49% | 81% | 81% |
| Median spread (two-sided) | 46% | 39% | 37% |
| Trade-to-trade volatility | 0.100 | 0.124 | 0.119 |

**Market-maker risk** (median, with 10th–90th percentile)

| | Fixed spread | Inventory-aware |
| --- | --- | --- |
| P&L at last prices | -12 (-131 to +83) | -95 (-268 to +100) |
| P&L if liquidated into bids | -565 (-865 to -270) | -735 (-965 to -374) |
| Realized P&L | +5 (-11 to +103) | +25 (-6 to +178) |
| Max drawdown (share of capital) | 4% (2% to 6%) | 5% (3% to 7%) |
| Player purchases bought from the market maker | 2% | 1% |
| Runs that hit the drawdown stop | n/a | 0% |
| Inventory-limit breaches | 0 | 0 |

![Market-maker P&L over time](figures/2_mm_pnl_over_time.png)

## Why

- **Fixed spread:** its bids gave explorers somewhere to sell duplicates (sell-through +8.2 pts [+7.6, +8.8]); only 2% of player purchases came from it, because its asks sat above explorers' cheaper listings; buyers paid more relative to catalog value.
- **Inventory-aware:** its bids gave explorers somewhere to sell duplicates (sell-through +7.0 pts [+6.6, +7.3]); only 1% of player purchases came from it, because its asks sat above explorers' cheaper listings; buyers paid more relative to catalog value.

- **Inventory risk was small here:** even the fixed-spread maker's 90th-percentile drawdown was 6% of capital, so the inventory-aware controls had little to protect against and mostly cost it fills (see the paired comparison below).

Buyers mostly need *supply* of scarce types. A market maker can't create supply; it can only move it in time, and it charges a spread to do so. Differences whose intervals include zero are reported as no clear change at this sample size.

## Inventory-aware vs fixed spread

Paired on the same test seeds (inventory-aware minus fixed spread).

| Metric | Difference [95% interval] |
| --- | --- |
| Collector completion | +0.0 pts [-1.0, +1.1] |
| Impatient buyers served | -0.5 pts [-0.8, -0.2] |
| Price paid ÷ catalog value | +0.3 pts [+0.0, +0.5] |
| Market-maker P&L at last prices (coins) | -54 [-103, -6] |
| Market-maker P&L if liquidated (coins) | -123 [-201, -49] |
| Max drawdown | +0.9 pts [+0.4, +1.4] |

On validation seeds the chosen inventory-aware setting had median P&L +48; on the untouched test seeds it was -95. That drop is the expected cost of picking the best of many settings on a small sample, and is why only test-seed numbers are reported as results.

## Stress scenarios

| Scenario | Δ completion, fixed | Δ completion, inventory | Δ price index, fixed | Δ price index, inventory | MM median P&L fixed / inventory |
| --- | --- | --- | --- | --- | --- |
| thin | +0.7 pts [-2.3, +3.5] | -0.6 pts [-3.7, +2.5] | +2.6 pts [+2.0, +3.3] | +3.2 pts [+2.4, +4.1] | -94 / -144 |
| high fee | +0.1 pts [-1.2, +1.5] | +0.7 pts [-1.0, +2.4] | +2.3 pts [+1.9, +2.7] | +2.2 pts [+1.7, +2.8] | -46 / -136 |
| slow players | -0.5 pts [-2.9, +1.8] | -0.1 pts [-2.2, +2.0] | +2.2 pts [+1.7, +2.8] | +2.0 pts [+1.5, +2.6] | +8 / -162 |
| demand shock | -1.0 pts [-2.8, +0.6] | -1.6 pts [-4.3, +1.2] | +2.6 pts [+1.9, +3.4] | +2.4 pts [+1.5, +3.2] | -28 / -58 |
| supply flood | -0.5 pts [-2.1, +1.1] | -0.2 pts [-1.5, +1.2] | +2.2 pts [+1.7, +2.6] | +2.3 pts [+1.8, +2.8] | -46 / -138 |

![Stress scenarios](figures/4_stress.png)

## Tuning

Both strategies got the same tuning budget. Settings ranked by the pre-registered objective (buyer access, subject to median P&L ≥ 0 and 90th-percentile drawdown ≤ 25%).

![Tuning landscape](figures/3_tuning.png)

**Fixed spread, validation**

| Setting | Buyer access W | Median P&L | p90 drawdown | Meets limits |
| --- | --- | --- | --- | --- |
| fixed(h=0.2,ref=mid) | 57% | -18 | 5% | no |
| fixed(h=0.1,ref=mid) | 57% | -94 | 18% | no |
| fixed(h=0.2,ref=last) | 56% | -251 | 10% | no |

**Inventory-aware, validation**

| Setting | Buyer access W | Median P&L | p90 drawdown | Meets limits |
| --- | --- | --- | --- | --- |
| inventory(h=0.2,k=0.35,ref=mid) | 57% | +48 | 6% | yes |
| inventory(h=0.1,k=0.15,ref=mid) | 56% | +48 | 13% | yes |
| inventory(h=0.2,k=0.15,ref=mid) | 57% | -0.5 | 3% | no |

## Reproduce

```
cd sim
python -m efsim study --out results
```

Source hash `7d137f50904c6cf5`, commit `be76490663`, Python 3.13.16, 501s. Per-run results: `tune_runs.csv`, `validate_runs.csv`, `test_runs.csv`, `stress_runs.csv`; configuration and seeds: `manifest.json`.

All numbers here are simulated and depend on the model's assumptions (docs/sim-protocol.md, "Known limitations").