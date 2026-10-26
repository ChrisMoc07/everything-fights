import type { Catalog } from "../catalog.js";
import { marketFor } from "../catalog.js";
import type { Arena } from "./arena.js";
import type { Exchange } from "./exchange.js";

const TIER_ORDER = ["legendary", "epic", "rare", "uncommon", "common"];

/**
 * What anyone can see about a player: their trade binder (which fighters they own, how many),
 * and their arena record. Coins and open orders stay private.
 */
export async function publicProfile(exchange: Exchange, catalog: Catalog, arena: Arena | undefined, player: string) {
  const e = exchange.state;
  if (player.startsWith("SYSTEM_") || !e.accounts.has(player)) return null;
  const binder = catalog.types
    .map((t) => ({ id: t.id, tier: t.tier, count: e.holding(player, marketFor(catalog, t.id)!).owned }))
    .filter((b) => b.count > 0)
    .sort((a, b) => TIER_ORDER.indexOf(a.tier) - TIER_ORDER.indexOf(b.tier) || a.id.localeCompare(b.id))
    .map(({ id, count }) => ({ id, count }));
  const sets = (catalog.sets ?? []).filter((s) => {
    const members = catalog.types.filter((t) => t.set === s.id);
    return members.length > 0 && members.every((t) => binder.some((b) => b.id === t.id));
  });
  return {
    playerId: player,
    binder,
    distinct: binder.length,
    units: binder.reduce((n, b) => n + b.count, 0),
    completeSets: sets.map((s) => s.id),
    arena: arena ? await arena.summary(player) : null,
  };
}
