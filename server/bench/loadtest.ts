// Load test: many players trading at once over real HTTP, then a full consistency check.
//   npx tsx bench/loadtest.ts --db postgres://... --players 200 --seconds 30 --concurrency 64
// Defaults to the embedded database, which is slower than real Postgres.
import { performance } from "node:perf_hooks";
import { loadCatalog } from "../src/catalog.js";
import { migrate, openDb } from "../src/db/db.js";
import { RECON_VIEWS } from "../src/db/persist.js";
import { checkInvariants, snapshot } from "../src/engine/index.js";
import { buildApp } from "../src/http/app.js";
import { Exchange } from "../src/service/exchange.js";

function arg(name: string, def: string): string {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1]! : def;
}

const DB = arg("db", "pglite:memory");
const PLAYERS = Number(arg("players", "100"));
const SECONDS = Number(arg("seconds", "20"));
const CONCURRENCY = Number(arg("concurrency", "32"));
const MARKETS = ["mug_v1", "cactus_v1", "guitar_v1"];
const ADMIN = "load-test-admin-key-123";

// a tiny seeded random so runs are comparable
let seed = 42;
const rand = () => ((seed = (seed * 1_103_515_245 + 12_345) % 2 ** 31) / 2 ** 31);
const pick = <T>(xs: T[]) => xs[Math.floor(rand() * xs.length)]!;

const db = await openDb(DB);
if (DB.startsWith("postgres")) {
  // start clean every run
  await db.exec("DROP SCHEMA public CASCADE; CREATE SCHEMA public;");
}
await migrate(db);
const exchange = await Exchange.open(db);
const app = buildApp({ db, exchange, devLogin: true, adminKey: ADMIN, catalog: loadCatalog() });
await app.listen({ port: 0, host: "127.0.0.1" });
const addr = app.server.address();
const base = `http://127.0.0.1:${typeof addr === "object" && addr ? addr.port : 0}`;

async function call(method: string, path: string, body?: unknown, headers: Record<string, string> = {}) {
  const r = await fetch(base + path, {
    method,
    headers: body === undefined ? headers : { "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await r.text();
  return { status: r.status, json: text ? JSON.parse(text) : null };
}

// ---- setup: players with coins and units
console.log(`setup: ${PLAYERS} players on ${DB.split("@").pop()}`);
const tokens: string[] = [];
for (let i = 0; i < PLAYERS; i++) {
  const id = `load_${i}`;
  const login = await call("POST", "/v1/dev/login", { playerId: id });
  tokens.push(login.json.token);
  for (const m of MARKETS) {
    await call("POST", "/v1/admin/issue", { playerId: id, kind: "units", amount: 50, market: m, rewardRef: `seed:${id}:${m}` }, { "x-admin-key": ADMIN });
  }
  await call("POST", "/v1/admin/issue", { playerId: id, kind: "coins", amount: 100_000, rewardRef: `seed:${id}:coins` }, { "x-admin-key": ADMIN });
}

// ---- run
type Kind = "order" | "cancel" | "book";
const lat: Record<Kind, number[]> = { order: [], cancel: [], book: [] };
const statuses = new Map<number, number>();
const openOrders: { token: string; id: string }[] = [];
let keyN = 0;
const until = performance.now() + SECONDS * 1000;

async function worker() {
  while (performance.now() < until) {
    const roll = rand();
    const token = pick(tokens);
    const auth = { authorization: `Bearer ${token}` };
    const t0 = performance.now();
    let kind: Kind;
    let r;
    if (roll < 0.8) {
      kind = "order";
      const side = rand() < 0.5 ? "buy" : "sell";
      const price = 45 + Math.floor(rand() * 11); // narrow band: lots of matching
      r = await call("POST", "/v1/orders", { market: pick(MARKETS), side, price, quantity: 1 + Math.floor(rand() * 3) },
        { ...auth, "idempotency-key": `k${keyN++}` });
      if (r.status === 201 && r.json.remainingQty > 0) openOrders.push({ token, id: r.json.orderId });
    } else if (roll < 0.92 && openOrders.length) {
      kind = "cancel";
      const o = openOrders.splice(Math.floor(rand() * openOrders.length), 1)[0]!;
      r = await call("DELETE", `/v1/orders/${o.id}`, undefined, { authorization: `Bearer ${o.token}`, "idempotency-key": `k${keyN++}` });
    } else {
      kind = "book";
      r = await call("GET", `/v1/markets/${pick(MARKETS)}`);
    }
    lat[kind].push(performance.now() - t0);
    statuses.set(r.status, (statuses.get(r.status) ?? 0) + 1);
  }
}

console.log(`running: ${CONCURRENCY} clients for ${SECONDS}s`);
const start = performance.now();
await Promise.all(Array.from({ length: CONCURRENCY }, worker));
const elapsed = (performance.now() - start) / 1000;

// ---- check: memory obeys every invariant, the database agrees with memory, recon views are empty
const violations = checkInvariants(exchange.state);
const recon: Record<string, number> = {};
for (const v of RECON_VIEWS) recon[v] = (await db.query(`SELECT * FROM ${v}`)).rows.length;
const rebuilt = await Exchange.open(db);
const same = JSON.stringify(snapshot(rebuilt.state)) === JSON.stringify(snapshot(exchange.state));

const pct = (xs: number[], p: number) => {
  const s = [...xs].sort((a, b) => a - b);
  return s.length ? s[Math.min(s.length - 1, Math.floor((p / 100) * s.length))]!.toFixed(1) : "-";
};
const total = Object.values(lat).reduce((n, xs) => n + xs.length, 0);
const writes = lat.order.length + lat.cancel.length;

console.log(`\n| | requests | p50 ms | p95 ms | p99 ms |`);
console.log(`|---|---:|---:|---:|---:|`);
for (const k of Object.keys(lat) as Kind[]) console.log(`| ${k} | ${lat[k].length} | ${pct(lat[k], 50)} | ${pct(lat[k], 95)} | ${pct(lat[k], 99)} |`);
console.log(`\n${total} requests in ${elapsed.toFixed(1)}s: ${(total / elapsed).toFixed(0)} req/s, ${(writes / elapsed).toFixed(0)} writes/s`);
console.log(`trades: ${exchange.state.trades.length}, commands logged: ${exchange.state.commandLog.length}`);
const bs = exchange.batchSizes;
console.log(`transactions: ${bs.length}, commands per transaction: avg ${(bs.reduce((a, b) => a + b, 0) / Math.max(bs.length, 1)).toFixed(1)}, max ${Math.max(0, ...bs)}`);
console.log(`status codes: ${[...statuses].map(([s, n]) => `${s}×${n}`).join(", ")}`);
console.log(`invariant violations: ${violations.length}`);
console.log(`recon views with rows: ${Object.values(recon).filter((n) => n > 0).length}`);
console.log(`database rebuilds to identical state: ${same}`);

await app.close();
await db.close();
if (violations.length || !same || Object.values(recon).some((n) => n > 0)) process.exit(1);
