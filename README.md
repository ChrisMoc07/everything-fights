# Everything Fights

A Swift iPhone game that turns photographed objects into collectible fighters, with a
player exchange for trading standardized fighter units, and a market simulator for
studying liquidity and market-making strategies.

**Status: Phase 0 / Phase 2 core.** The exchange engine, its spec, the Postgres schema
and the test suite exist and pass. The iOS app, the HTTP service layer and the simulator
are not built yet.

## Repo layout

```
docs/matching-rules.md      the spec: units, order rules, settlement, states, invariants
server/                     TypeScript exchange core
  src/engine/               pure, deterministic matching engine (no I/O, no clock)
    types.ts                orders, trades, ledger, commands, results
    book.ts                 order book with price-time priority
    engine.ts               the sequencer: validate -> reserve -> match -> settle
    invariants.ts           checks every invariant in the spec; state snapshots
  src/db/persist.ts         writes engine state into Postgres (projection + tests)
  migrations/001_init.sql   authoritative schema, constraints, reconciliation views
  test/                     scenario, randomized and database tests
sim/                        (next) Python simulator driving the same engine
ios/                        (next) SwiftUI app
```

## Run it

```bash
cd server
npm install
npm test           # 51 tests: scenarios, 2000+ randomized histories, Postgres (PGlite)
npm run typecheck
```

The database tests run real Postgres compiled to WebAssembly (PGlite), so no server is needed.

## What is verified today

Every failure test from the development plan has a matching automated test:

| Plan failure test | Test |
| --- | --- |
| Two buyers compete for the last unit | `engine.test.ts` › two buyers compete |
| Retry after a lost response | request-key replay returns the recorded result; state unchanged |
| Crash before / after commit | command-log replay rebuilds identical state; DB trigger refuses half-written trades |
| Cancel racing a fill | partial-fill cancel releases only the remainder; losing cancel is rejected |
| Forged or invalid requests | 15 rejection cases, each proven to leave state unchanged |
| Repeated / late notifications | strictly increasing event ids for consumer dedupe |
| Catalog versions | `cactus_v1` and `cactus_v2` never match; DB enforces name = type + version |

Plus randomized testing (fast-check): thousands of random command sequences, including
forged cancels, garbage prices and retries, with all invariants checked after **every**
command; replay determinism; and engine-to-database agreement where every
reconciliation view must come back empty.

**Mutation check:** seven deliberately planted bugs (wrong execution price, over-release on
cancel, no dedupe, lost fee, reversed time priority, no self-trade check, ignoring reserved
coins) were each caught by the suite.

## Design decisions (short)

- **One sequencer.** Commands apply one at a time. In production that is a `SELECT … FOR UPDATE`
  on the single `sequencer` row; correctness first, measure throughput later.
- **Validate, then mutate.** Every check runs before any state changes, so a rejection is a no-op.
- **Integers only.** Prices, coins and quantities are safe integers; fees are floored.
- **Execute at the resting price.** Buyers' unused reservation is released automatically.
- **Seller pays the fee**, so a buy reservation is exactly `limit × quantity`.
- **Self-trade: reject** the incoming order if it would cross the account's own resting order.
- **Request keys** are scoped per account and remember rejections too.

## Known limits / next steps

1. Service layer: HTTP API + auth, applying each command inside one Postgres transaction
   (request_log lookup, sequencer lock, writes, outbox) — and the crash tests against it.
2. Request-log retention policy (keys currently live forever in memory).
3. Python simulator using this engine (via a small CLI/JSON bridge) for the three
   market-maker conditions.
4. SwiftUI app: scan → classify → reveal → collection book.
5. Load test the sequencer and record where it saturates.
