# Everything Fights

A Swift iPhone game that turns photographed objects into collectible fighters, with a
player exchange for trading standardized fighter units, and a market simulator for
studying liquidity and market-making strategies.

**Status:** exchange engine, Postgres schema and HTTP service with price history, market overview,
leaderboard, Arena with weekly seasons, direct player-to-player trades, collection set bonuses, daily
rewards, public trade binders, Sign in with Apple, push, safety tools and activity feed (157 tests); market simulator and its first study (19 tests); iPhone app
with a fully tested Swift core (143 tests, including end-to-end runs against the real server).

**Accounts and safety:** Sign in with Apple (the server verifies Apple's RS256 signature, audience,
expiry and a one-time nonce itself), push notifications over APNs HTTP/2 from a durable outbox
(new offers, accepted offers, attacks on your defense), per-player and per-address rate limits,
offer limits per day, a word filter on offer notes, blocking and reporting. Ships as a Docker image
with `/healthz` and `/readyz`; CI builds the image and checks it answers. See [docs/deploy.md](docs/deploy.md).

**Direct trades:** offer coins and fighters for someone else's. Nothing is locked while an offer is
open; when it's accepted the matching engine settles both sides in one `swap` command, or refuses if
either side no longer has the goods. Swaps go through the same command log, ledger and invariant
checks as order-book trades (a swap's coin rows must sum to zero, enforced by the database at commit),
and the randomized property tests mix swaps in with everything else.

**Arena (async PvP):** players set a defense team; others attack it. The server picks the seed and
runs every battle with a TypeScript port of the Swift battle engine, then moves Elo ratings in one
transaction. The phone replays the battle from the seed and checks its event fingerprint against
the server's. The two engines are pinned to 300 shared golden battles
([catalog/battle-golden.json](catalog/battle-golden.json)) that both test suites must reproduce exactly.

**Look and feel:** GPU holographic foil (Metal), staged rarity reveals with shockwaves, a unique
effect for every move, element-lit arenas, synthesized sound effects, haptics, and cards you can
pick up and spin. The 10 design rules are in [docs/design.md](docs/design.md), with the numbers
enforced by tests. CI builds the app and screenshots every screen on each push.

## Repo layout

```
catalog/                      shared by the server and the app
  catalog.json                30 fighters, tiers, sets and their bonuses, elements, Arena leagues and seasons, daily rewards
  battle-golden.json          300 fights both battle engines must reproduce exactly
docs/                         matching rules, simulator protocol, design rules
server/                       TypeScript
  src/engine/                 the matching engine (pure, no clock, no I/O)
  src/game/                   battle engine port + SplitMix64
  src/service/                exchange (engine + Postgres), arena, seasons, offers, sets, claims, daily rewards, activity, market data
  src/http/app.ts             builds the server
  src/http/routes/            one file per area: session, account, orders, claims, markets, rewards, arena, progress, offers, admin
  src/db/                     Postgres / embedded Postgres, migrations runner
  migrations/                 SQL schema
  test/                       one test file per area
sim/                          Python market simulator + market-maker study
ios/EverythingFightsKit/      Swift package: all game logic, tested on Linux too
  Sources/.../                Catalog, Fighters, Battle, Arena, Scanning, Collection, Progression,
                              Rewards, Trading, Activity, Watchlist, Network, Sync, Design, Audio, Demo
ios/App/Sources/              the SwiftUI app
  App/  Model/  Services/     entry point, AppModel (split by area), camera/Vision/haptics/sound
  Design/  Components/        visual toolkit (glow, foil, shaders...) and small shared views
  Features/                   one folder per screen: Scan, Reveal, Collection, Card, Battle,
                              Arena, Market, Trades, Inbox, Rewards, Profile, Onboarding
.github/workflows/ci.yml      everything, plus iPhone screenshots
```

## Run it

```bash
cd server
npm install
npm test             # 157 tests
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
| POST | `/v1/auth/apple` | none | Sign in with Apple `{identityToken, nonce, playerId?}`: checks Apple's signature, audience, expiry and nonce; first sign-in claims a name |
| GET | `/v1/names/:name` | none | Is this player name free? |
| POST | `/v1/dev/login` | none (dev only) | Log in as a player id; grants starter coins once |
| POST | `/v1/logout` | token | Revoke the token |
| GET | `/v1/me` | token | Coins, holdings, open orders |
| GET | `/v1/me/orders` | token | Order history |
| GET | `/v1/me/events?after=N` | token | Your events after a cursor (dedupe by `eventId`) |
| POST | `/v1/orders` | token + `Idempotency-Key` | Limit order `{market, side, price, quantity}` |
| DELETE | `/v1/orders/:id` | token + `Idempotency-Key` | Cancel the unfilled remainder |
| GET | `/v1/markets` | none | Every market: last price, 24h change and volume, best bid/ask, 24h sparkline |
| GET | `/v1/markets/:market` | none | Price levels and recent trades (anonymous) |
| GET | `/v1/markets/:market/history?bucket=3600&limit=48` | none | OHLC candles; empty buckets carry the last close |
| GET | `/v1/leaderboard?limit=20` | optional token | Top collectors (distinct fighters, then units); your own row when signed in |
| POST | `/v1/claims/scan` | token | Turn a scan into one tradable unit `{fighterType, claimId}`; daily limit enforced here |
| GET | `/v1/me/claims` | token | Scan claims left today |
| GET | `/v1/me/activity` | token | Your trades, rewards and arena fights, newest first |
| GET | `/v1/rewards/daily` | token | Today's login reward and your streak |
| POST | `/v1/rewards/daily` | token | Collect it (once a day; retries pay nothing) |
| GET | `/v1/arena/me` | token | Rating, league, rank, record, defense team, fights left today, recent battles |
| PUT | `/v1/arena/defense` | token | Set your defense team `{team}` (1-3 fighters you own) |
| GET | `/v1/arena/opponents` | token | Players near your rating, their teams, and what a win or loss is worth |
| POST | `/v1/arena/fights` | token + `Idempotency-Key` | Fight `{opponent, team}`; the server picks the seed and runs it |
| GET | `/v1/arena/fights/:id` | token | One battle (either player), with the seed to replay it |
| GET | `/v1/arena/leaderboard` | none | Top ratings and the league thresholds |
| GET | `/v1/arena/season` | token | This week's season (fights so far, league, reward) and last week's result |
| POST | `/v1/arena/season/claim` | token | Collect last season's coins (needs enough fights; retries pay nothing) |
| GET | `/v1/sets` | token | Each collection set: which fighters you own, the bonus, claimed or not |
| POST | `/v1/sets/:id/claim` | token | Collect a set bonus once you own one of every fighter in it |
| GET | `/v1/players/:id` | token | Another player's binder (fighters and counts) and arena record; never coins |
| GET | `/v1/offers` | token | Trade offers sent to you and by you |
| POST | `/v1/offers` | token + `Idempotency-Key` | Offer `{to, give, want, note}`; each side is `{coins, fighters: {id: n}}` |
| POST | `/v1/offers/:id/accept` | token | Receiver accepts: both sides swap at once (safe to retry) |
| POST | `/v1/offers/:id/decline` | token | Receiver says no |
| POST | `/v1/offers/:id/cancel` | token | Sender takes it back |
| PUT | `/v1/devices` | token | Register this phone for push `{token, sandbox}` |
| DELETE | `/v1/devices/:token` | token | Stop pushes to this phone |
| GET | `/v1/blocks` | token | Players you've blocked |
| PUT / DELETE | `/v1/blocks/:player` | token | Block or unblock (they can't send you offers; they aren't told) |
| POST | `/v1/reports` | token | Report a player `{player, reason, detail?, offerId?}` |
| POST | `/v1/admin/issue` | `x-admin-key` | Server-side issuance of coins or units |
| GET | `/v1/admin/reports` | `x-admin-key` | Most-reported players, with reasons |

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
| Trade offer goes stale | accept re-checks both sides at that moment; units locked in a sell order can't be swapped |
| Crash between swap and offer update | the swap id is in the command log, so the offer still reads as accepted and a retry is a replay |

Plus randomized testing: thousands of random command sequences with every invariant checked
after every command, and random histories run through the service where the database must
equal memory, every reconciliation view must be empty, and a restart must rebuild identical state.

**Mutation checks:** bugs were planted on purpose to make sure the tests notice them.
All seven engine bugs (wrong price, over-release, no dedupe, lost fee, reversed priority,
no self-trade check, ignoring reservations) and the service bugs (no rollback after a failed
commit, seller inventory not saved, auth skipped, unknown fields silently dropped) were caught.
Removing the command queue makes the concurrency test hang rather than fail cleanly, and taking
the account from the request body is already blocked by strict input validation.

## Load test

`server/bench/loadtest.ts` starts the real HTTP server, signs in 200 players, and has 64 clients
place and cancel orders as fast as they can for 30 seconds. Then it checks every engine invariant,
every reconciliation view, and that rebuilding from the command log gives identical state.

Postgres 16 on one machine (same box as the server):

| | writes/s | order p50 | order p99 | commands per transaction |
|---|---:|---:|---:|---:|
| one command per transaction | 250 | 249 ms | 349 ms | 1.0 |
| group commit (current) | 1,123 | 53 ms | 106 ms | 16.9 avg, 35 max |

Group commit: while one transaction is writing, new commands queue up; the next transaction
applies and writes all of them with one multi-row statement per table, and only then answers
those callers. Nobody hears "done" before it's on disk, and a failed write fails the whole batch
and rebuilds memory from the log. Both runs: 0 invariant violations, 0 recon rows, identical rebuild.

```
cd server
npx tsx bench/loadtest.ts --db postgres://user@host/db --players 200 --seconds 30 --concurrency 64
```

## Design decisions

- **One writer.** One process owns the engine; the `sequencer` row lock also serializes writers.
- **Validate, then mutate.** Every check runs before any state changes, so a rejection is a no-op.
- **Integers only.** Prices, coins and quantities are safe integers; fees are floored.
- **Execute at the resting price.** Buyers' unused reservation is released automatically.
- **Seller pays the fee**, so a buy reservation is exactly `limit × quantity`.
- **Self-trade: reject** the incoming order if it would cross the account's own resting order.
- **Strict API input.** Unknown fields and wrong types are rejected, never coerced.
- **Offers don't escrow.** Locking goods for an offer that may never be answered would freeze the
  market; instead the swap checks both sides when it runs and is all-or-nothing.
- **Seasons are read from history.** A season's result is the rating after your last fight before
  it ended, so nothing has to run at midnight and the payout can be claimed any time later.
- **Mastery is cosmetic.** Fighting with a type earns stars on its card, never stats.

## Next

1. Run the app on a real iPhone (needs a Mac; see ios/README.md).
2. Put the server online (docs/deploy.md) and turn on push with an APNs key.
3. Request-log retention policy.
