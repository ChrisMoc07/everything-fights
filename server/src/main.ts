import { loadCatalog } from "./catalog.js";
import { migrate, openDb } from "./db/db.js";
import { buildApp } from "./http/app.js";
import { Arena } from "./service/arena.js";
import { ClaimLedger } from "./service/claims.js";
import { Offers } from "./service/offers.js";
import { Seasons } from "./service/seasons.js";
import { CollectionSets } from "./service/sets.js";
import { DailyRewards } from "./service/rewards.js";
import { Exchange } from "./service/exchange.js";

// Configuration (environment variables):
//   DATABASE_URL  postgres://... or pglite:./data (default: embedded database in ./data)
//   PORT          default 3000
//   DEV_LOGIN     "1" enables POST /v1/dev/login (local development only)
//   ADMIN_KEY     enables /v1/admin/* when set (at least 16 characters)
//   FEE_BPS       seller fee in basis points, default 0
//   HOST          interface to listen on, default 127.0.0.1 (use 0.0.0.0 to test from a phone on your Wi-Fi)
//   SCAN_CLAIMS_PER_DAY  tradable units a player can claim from scans per UTC day, default 12
const env = process.env;
const databaseUrl = env.DATABASE_URL ?? "pglite:./data";
const port = Number(env.PORT ?? 3000);
const adminKey = env.ADMIN_KEY && env.ADMIN_KEY.length >= 16 ? env.ADMIN_KEY : undefined;

const db = await openDb(databaseUrl);
const applied = await migrate(db);
if (applied.length) console.log(`migrations applied: ${applied.join(", ")}`);

const exchange = await Exchange.open(db, { feeBps: Number(env.FEE_BPS ?? 0) });
const catalog = loadCatalog();
const claims = new ClaimLedger(Number(env.SCAN_CLAIMS_PER_DAY ?? 12));
await claims.load(db);
const arena = new Arena(db, catalog, (player, market) => exchange.state.holding(player, market).owned);
const rewards = new DailyRewards(exchange, catalog.dailyRewards ?? [20, 25, 30, 40, 50, 60, 150]);
await rewards.load(db);
const offers = new Offers(db, exchange, catalog);
const seasons = arena.config.season
  ? new Seasons(db, exchange, arena.config.season, arena.config.leagues, arena.config.startRating)
  : undefined;
const sets = new CollectionSets(db, exchange, catalog);
const app = buildApp({
  db, exchange, devLogin: env.DEV_LOGIN === "1", adminKey, catalog, claims, arena, rewards, offers, seasons, sets, logger: true,
});

const host = env.HOST ?? "127.0.0.1";
await app.listen({ port, host });
console.log(`Everything Fights exchange on http://${host}:${port} (db: ${databaseUrl.split("@").pop()}, ${catalog.types.length} fighter types)`);

const shutdown = async () => {
  await app.close();
  await db.close();
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
