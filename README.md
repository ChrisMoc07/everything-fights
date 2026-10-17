# Everything Fights

A Swift iPhone game that turns photographed objects into collectible fighters, with a
player exchange for trading standardized fighter units, and a market simulator for
studying liquidity and market-making strategies.

**Status:** exchange engine, Postgres schema and HTTP service (80 tests); market simulator and its
first study (19 tests); iPhone app with a fully tested Swift core (45 tests, including an
end-to-end run against the real server). CI runs everything, including the iOS build, on every push.

## Repo layout

```
docs/matching-rules.md       the spec: units, order rules, settlement, states, invariants
server/                      TypeScript exchange
  src/engine/                pure, deterministic matching engine (no I/O, no clock)
  src/service/exchange.ts    engine + Postgres: one transaction per command, rebuild on failure
  src/service/auth.ts        bearer-token sessions (only token hashes are stored)
  src/http/app.ts            HTTP API (Fastify)
  src/db/                    Postgres / embedded-Postgres adapters, migrations runner
  src/main.ts                server entry point
  migrations/                schema, constraints, reconciliation views, command log
  test/                      engine, randomized, database, service and HTTP tests
  src/sim/bridge.ts          the engine over stdin/stdout, for the simulator
sim/                         Python market simulator + market-maker study (see sim/README.md)
docs/sim-protocol.md         the study's question, model, metrics and pre-registered protocol
catalog/catalog.json         the 30 fighter types; one file shared by the server and the app
ios/EverythingFightsKit/     Swift package: all game logic, API client, offline sync (see ios/README.md)
ios/App/                     SwiftUI app: camera, Apple Vision, on-device language model, screens
.github/workflows/ci.yml     server, simulator, Swift core on Linux, iOS app on macOS
ios/                         (next) SwiftUI app
```

## Run it

```bash
cd server
npm install
npm test             # 80 tests
npm run typecheck
```

Start a local server (embedded Postgres in `server/data`, nothing else to install):

```bash
# Windows Command Prompt
set DEV_LOGIN=1&& npm run dev
# macOS / Linux
DEV_LOGIN=1 npm run dev
```

Then:

```bash
curl -X POST localhost:3000/v1/dev/login -H "content-type: application/json" -d "{\"playerId\":\"alice\"}"
curl localhost:3000/v1/me -H "authorization: Bearer <token>"
```

Set `DATABASE_URL=postgres://...` to use a real Postgres server instead.

## API

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| POST | `/v1/dev/login` | none (dev only) | Log in as a player id; grants starter coins once |
| POST | `/v1/logout` | token | Revoke the token |
| GET | `/v1/me` | token | Coins, holdings, open orders |
| GET | `/v1/me/orders` | token | Order history |
| GET | `/v1/me/events?after=N` | token | Your events after a cursor (dedupe by `eventId`) |
| POST | `/v1/orders` | token + `Idempotency-Key` | Limit order `{market, side, price, quantity}` |
| DELETE | `/v1/orders/:id` | token + `Idempotency-Key` | Cancel the unfilled remainder |
| GET | `/v1/markets/:market` | none | Price levels and recent trades (anonymous) |
| POST | `/v1/claims/scan` | token | Turn a scan into one tradable unit `{fighterType, claimId}`; daily limit enforced here |
| GET | `/v1/me/claims` | token | Scan claims left today |
| POST | `/v1/admin/issue` | `x-admin-key` | Server-side issuance of coins or units |

A retried request with the same `Idempotency-Key` returns the original result with the
header `idempotent-replayed: true`; the same key with different contents gets `422`.

## How a command is made durable

1. Commands go through one queue, so they apply strictly one at a time.
2. The engine applies the command in memory.
3. One Postgres transaction locks the `sequencer` row, appends the command and its result to
   `command_log`, and writes every row it touched (balances, inventory, orders, trades,
   ledger, issuance, outbox).
4. If that transaction fails for any reason, memory is discarded and rebuilt by replaying
   `command_log`, so memory and disk never disagree.
5. On startup the engine is rebuilt the same way.

## What is verified

| Failure test from the plan | Covered by |
| --- | --- |
| Two buyers compete for the last unit | engine test + parallel requests through the service |
| Retry after a lost response | replayed result, also after a server restart, and over HTTP |
| Crash before / after commit | faults injected at 4 points inside the commit: nothing saved, memory rolled back, retry succeeds |
| Cancel racing a fill | partial-fill cancel releases only the remainder; losing cancel is rejected |
| Forged or invalid requests | 15 engine rejection cases; over HTTP, unknown fields rejected, account comes only from the token, other players' orders look not-found |
| Repeated / late notifications | increasing event ids; per-player event feed with a cursor |
| Catalog versions | `cactus_v1` and `cactus_v2` never match; DB enforces name = type + version |

Plus randomized testing: thousands of random command sequences with every invariant checked
after every command, and random histories run through the service where the database must
equal memory, every reconciliation view must be empty, and a restart must rebuild identical state.

**Mutation checks:** bugs were planted on purpose to make sure the tests notice them.
All seven engine bugs (wrong price, over-release, no dedupe, lost fee, reversed priority,
no self-trade check, ignoring reservations) and the service bugs (no rollback after a failed
commit, seller inventory not saved, auth skipped, unknown fields silently dropped) were caught.
Removing the command queue makes the concurrency test hang rather than fail cleanly, and taking
the account from the request body is already blocked by strict input validation.

## Design decisions

- **One writer.** One process owns the engine; the `sequencer` row lock also serializes writers.
- **Validate, then mutate.** Every check runs before any state changes, so a rejection is a no-op.
- **Integers only.** Prices, coins and quantities are safe integers; fees are floored.
- **Execute at the resting price.** Buyers' unused reservation is released automatically.
- **Seller pays the fee**, so a buy reservation is exactly `limit × quantity`.
- **Self-trade: reject** the incoming order if it would cross the account's own resting order.
- **Strict API input.** Unknown fields and wrong types are rejected, never coerced.

## Next

1. Run the app on a real iPhone (needs a Mac; see ios/README.md).
2. Real sign-in (Sign in with Apple) to replace dev login.
3. Load test the sequencer and record where it saturates.
4. Request-log retention policy.
