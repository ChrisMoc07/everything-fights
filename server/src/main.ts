import { loadCatalog } from "./catalog.js";
import { migrate, openDb } from "./db/db.js";
import { buildApp } from "./http/app.js";
import { AppleVerifier } from "./service/apple.js";
import { Arena } from "./service/arena.js";
import { ClaimLedger } from "./service/claims.js";
import { ApnsPusher } from "./push/apns.js";
import { Notifier } from "./push/notifier.js";
import { Offers } from "./service/offers.js";
import { Safety } from "./service/safety.js";
import { TextGuard } from "./service/textguard.js";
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
//   TRUST_PROXY   "1" when running behind a load balancer (Fly, Render, ...)
//   RATE_PER_MINUTE / RATE_ANON_PER_MINUTE  request limits, default 240 signed in / 60 signed out
//   BLOCKED_WORDS comma-separated words not allowed in offer notes
//   APNS_KEY_ID / APNS_TEAM_ID / APNS_KEY  push notifications (APNS_KEY is the .p8 contents)
//   APPLE_BUNDLE_ID  turns on Sign in with Apple for this bundle id (e.g. com.christianmoczarny.everythingfights)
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
const safety = new Safety(db, (id) => exchange.state.accounts.has(id));
const pusher =
  env.APNS_KEY && env.APNS_KEY_ID && env.APNS_TEAM_ID
    ? new ApnsPusher({ key: env.APNS_KEY, keyId: env.APNS_KEY_ID, teamId: env.APNS_TEAM_ID, topic: env.APPLE_BUNDLE_ID ?? "" })
    : null;
const notifier = new Notifier(db, pusher);
const offers = new Offers(db, exchange, catalog, undefined, {}, { safety, notes: TextGuard.fromEnv(env.BLOCKED_WORDS), notifier });
arena.onFight = (f) =>
  notifier.notify(f.opponent, "defended", f.result === "win" ? `${f.attacker} beat your defense` : `Your defense held vs ${f.attacker}`,
    `${f.opponentRating.after - f.opponentRating.before >= 0 ? "+" : ""}${f.opponentRating.after - f.opponentRating.before} rating`, {
      battleId: f.battleId,
    });
// retry anything that didn't go out (Apple down, server restarted)
setInterval(() => void notifier.flush().catch(() => {}), 60_000).unref();
const seasons = arena.config.season
  ? new Seasons(db, exchange, arena.config.season, arena.config.leagues, arena.config.startRating)
  : undefined;
const sets = new CollectionSets(db, exchange, catalog);
const apple = env.APPLE_BUNDLE_ID ? new AppleVerifier(env.APPLE_BUNDLE_ID) : undefined;
const app = buildApp({
  db, exchange, devLogin: env.DEV_LOGIN === "1", adminKey, catalog, claims, arena, rewards, offers, seasons, sets, apple, safety, notifier,
  rateLimit: { perMinute: Number(env.RATE_PER_MINUTE ?? 240), anonymousPerMinute: Number(env.RATE_ANON_PER_MINUTE ?? 60) },
  trustProxy: env.TRUST_PROXY === "1", logger: true,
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
