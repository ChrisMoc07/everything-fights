import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

export interface CatalogType {
  id: string;
  name: string;
  set: string;
  tier: "common" | "uncommon" | "rare" | "epic" | "legendary";
  catalogValue: number;
  archetype: string;
  element: string;
  abilities: string[];
  visionLabels: string[];
}

export interface CatalogSet {
  id: string;
  name: string;
  /** Coins for owning every fighter in the set. */
  reward?: number;
}

export interface Catalog {
  version: number;
  gameplayVersion: number;
  types: CatalogType[];
  sets?: CatalogSet[];
  /** Coins for each day of the weekly login streak. */
  dailyRewards?: number[];
}

const DEFAULT_PATH = fileURLToPath(new URL("../../catalog/catalog.json", import.meta.url));

/** Loads the shared fighter catalog (the same file the iOS app bundles). */
export function loadCatalog(path = DEFAULT_PATH): Catalog {
  const c = JSON.parse(readFileSync(path, "utf8")) as Catalog;
  const ids = new Set<string>();
  for (const t of c.types) {
    if (!/^[a-z][a-z0-9_]{0,48}$/.test(t.id)) throw new Error(`catalog: bad id ${t.id}`);
    if (ids.has(t.id)) throw new Error(`catalog: duplicate id ${t.id}`);
    ids.add(t.id);
  }
  if (!Number.isInteger(c.gameplayVersion) || c.gameplayVersion < 1) throw new Error("catalog: bad gameplayVersion");
  return c;
}

export function marketFor(c: Catalog, typeId: string): string | null {
  return c.types.some((t) => t.id === typeId) ? `${typeId}_v${c.gameplayVersion}` : null;
}
