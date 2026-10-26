import type { Db } from "../db/db.js";
import type { Stake } from "./offers.js";

export type ActivityItem =
  | { id: string; at: string; kind: "trade"; side: "buy" | "sell"; market: string; price: number; quantity: number }
  | { id: string; at: string; kind: "reward"; source: Source; coins?: number; market?: string; units?: number }
  | {
      id: string;
      at: string;
      kind: "arena";
      role: "attack" | "defense";
      opponent: string;
      result: "win" | "loss" | "draw";
      delta: number;
      battleId: number;
    }
  | { id: string; at: string; kind: "swap"; with: string; gave: Stake; got: Stake; offerId: number };

const iso = (d: unknown) => new Date(d as string).toISOString();

type Source = "starter" | "daily" | "scan" | "season" | "set" | "other";

function source(ref: string): Source {
  const head = ref.split(":")[0];
  return head === "starter" || head === "daily" || head === "scan" || head === "season" || head === "set" ? head : "other";
}

/** One player's history across the exchange, rewards and the arena, newest first. */
export async function activity(db: Db, player: string, limit: number): Promise<ActivityItem[]> {
  const trades = await db.query<{ id: string; market: string; price: number; quantity: number; buyer_id: string; executed_at: unknown }>(
    `SELECT id, market, price, quantity, buyer_id, executed_at FROM trades
      WHERE buyer_id = $1 OR seller_id = $1 ORDER BY seq DESC LIMIT $2`,
    [player, limit],
  );
  const rewards = await db.query<{ reward_ref: string; kind: string; market: string | null; amount: number; created_at: unknown }>(
    `SELECT reward_ref, kind, market, amount, created_at FROM issuance_events
      WHERE account_id = $1 ORDER BY seq DESC LIMIT $2`,
    [player, limit],
  );
  const fights = await db.query<{
    id: number;
    attacker: string;
    defender: string;
    winner: string | null;
    attacker_before: number;
    attacker_after: number;
    defender_before: number;
    defender_after: number;
    created_at: unknown;
  }>(
    `SELECT id, attacker, defender, winner, attacker_before, attacker_after, defender_before, defender_after, created_at
       FROM arena_battles WHERE attacker = $1 OR defender = $1 ORDER BY id DESC LIMIT $2`,
    [player, limit],
  );

  const swaps = await db.query<{ id: number; from_player: string; to_player: string; give: Stake; want: Stake; resolved_at: unknown }>(
    `SELECT id, from_player, to_player, give, want, resolved_at FROM trade_offers
      WHERE status = 'accepted' AND (from_player = $1 OR to_player = $1) ORDER BY resolved_at DESC LIMIT $2`,
    [player, limit],
  );

  const items: ActivityItem[] = [
    ...trades.rows.map((t) => ({
      id: `trade:${t.id}`,
      at: iso(t.executed_at),
      kind: "trade" as const,
      side: (t.buyer_id === player ? "buy" : "sell") as "buy" | "sell",
      market: t.market,
      price: Number(t.price),
      quantity: Number(t.quantity),
    })),
    ...rewards.rows.map((r) => ({
      id: `reward:${r.reward_ref}`,
      at: iso(r.created_at),
      kind: "reward" as const,
      source: source(r.reward_ref),
      ...(r.kind === "coins" ? { coins: Number(r.amount) } : { market: r.market ?? "", units: Number(r.amount) }),
    })),
    ...fights.rows.map((f) => {
      const mine = f.attacker === player;
      const won = f.winner === null ? "draw" : (f.winner === "attacker") === mine ? "win" : "loss";
      return {
        id: `arena:${f.id}`,
        at: iso(f.created_at),
        kind: "arena" as const,
        role: (mine ? "attack" : "defense") as "attack" | "defense",
        opponent: mine ? f.defender : f.attacker,
        result: won as "win" | "loss" | "draw",
        delta: mine ? f.attacker_after - f.attacker_before : f.defender_after - f.defender_before,
        battleId: Number(f.id),
      };
    }),
    ...swaps.rows.map((o) => {
      const sent = o.from_player === player;
      return {
        id: `swap:${o.id}`,
        at: iso(o.resolved_at),
        kind: "swap" as const,
        with: sent ? o.to_player : o.from_player,
        gave: sent ? o.give : o.want,
        got: sent ? o.want : o.give,
        offerId: Number(o.id),
      };
    }),
  ];
  return items.sort((a, b) => (a.at < b.at ? 1 : a.at > b.at ? -1 : 0)).slice(0, limit);
}
