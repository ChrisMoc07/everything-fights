# efsim: market simulator for the Everything Fights exchange

Does a market maker help players in a small game economy, or just make collections more expensive?
This simulator answers that with the **production matching engine**: Python agents send orders to
`server/src/sim/bridge.ts`, which runs the same TypeScript `Engine` the live exchange uses. No
second, friendlier copy of the matching rules exists.

- Question, model, metrics and pre-registered protocol: [`../docs/sim-protocol.md`](../docs/sim-protocol.md)
- Latest results: [`results/REPORT.md`](results/REPORT.md)

## Run

Needs Python 3.10+ and Node.js, with `npm install` already run in `server/`.

```bash
cd sim
pip install -r requirements.txt
python -m pytest                                    # 19 tests
python -m efsim run --mm inventory --seed 1         # one 3-day run, prints every metric
python -m efsim study --quick --out results-quick   # small study, about 2 minutes
python -m efsim study --out results                 # full study, about 10 minutes on 2 cores
```

## What's inside

| File | What it does |
| --- | --- |
| `efsim/bridge.py` | Starts the engine process and talks to it (one JSON line per call, about 0.1 ms) |
| `efsim/config.py` | Markets, scenarios, stress tests, strategy settings |
| `efsim/world.py` | The minute-by-minute loop, reaction delays, pre-generated exogenous inputs |
| `efsim/agents.py` | Explorers (sell duplicates), collectors (complete sets), impatient buyers |
| `efsim/market_maker.py` | Fixed-spread and inventory-aware market makers, liquidation valuation |
| `efsim/reference.py` | Public reference prices: catalog, last trade, EWMA, mid |
| `efsim/metrics.py` | Every metric with its denominator |
| `efsim/experiment.py` | Tune → validate → test → stress, paired bootstrap intervals, run manifest |
| `efsim/report.py` | Charts and `REPORT.md`, every sentence driven by the saved numbers |

## Design choices that keep the results honest

- **Same engine as production.** Queue priority, partial fills, fees, reservations and rejections are real.
- **Same world for every condition.** Arrivals, values, deadlines and scan results come from their
  own random streams, generated before the run, so a market maker never changes who shows up.
- **No look-ahead.** Agents decide from what was visible when they decided; orders land after a
  reaction delay, by which time the book may have moved.
- **Equal tuning for both strategies**, on seeds that are never used for the reported numbers.
- **Harsh inventory mark.** Liquidation P&L sells into other players' visible bids after fees and
  values anything beyond that depth at zero, so an optimistic last price can't hide a loss.
- **Reproducible.** Each study saves its seeds, configuration and a hash of the engine and simulator
  source in `manifest.json`.
