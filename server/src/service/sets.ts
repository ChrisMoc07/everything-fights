import type { Catalog } from "../catalog.js";
import { marketFor } from "../catalog.js";
import type { Db } from "../db/db.js";
import type { Exchange } from "./exchange.js";

export interface SetProgress {
  id: string;
  name: string;
  reward: number;
  fighters: { id: string; owned: boolean }[];
  owned: number;
  total: number;
  complete: boolean;
  claimed: boolean;
}

export class SetRejected extends Error {
  constructor(readonly code: "UNKNOWN_SET" | "SET_INCOMPLETE") {
    super(code);
  }
}

/**
 * Collection sets. Own at least one of every fighter in a set and you can claim its bonus,
 * once. You keep the fighters; the bonus is for finishing the page.
 */
export class CollectionSets {
  constructor(
    private readonly db: Db,
    private readonly exchange: Exchange,
    private readonly catalog: Catalog,
  ) {}

  private static ref(player: string, set: string) {
    return `set:${player}:${set}`;
  }

  private sets() {
    return (this.catalog.sets ?? []).map((s) => ({
      ...s,
      members: this.catalog.types.filter((t) => t.set === s.id).map((t) => t.id),
    }));
  }

  async status(player: string): Promise<SetProgress[]> {
    const { rows } = await this.db.query<{ reward_ref: string }>(
      "SELECT reward_ref FROM issuance_events WHERE account_id = $1 AND reward_ref LIKE 'set:%'",
      [player],
    );
    const claimed = new Set(rows.map((r) => r.reward_ref));
    return this.sets().map((s) => {
      const fighters = s.members.map((id) => ({ id, owned: this.exchange.state.holding(player, marketFor(this.catalog, id)!).owned > 0 }));
      const owned = fighters.filter((f) => f.owned).length;
      return {
        id: s.id,
        name: s.name,
        reward: s.reward ?? 0,
        fighters,
        owned,
        total: fighters.length,
        complete: owned === fighters.length && fighters.length > 0,
        claimed: claimed.has(CollectionSets.ref(player, s.id)),
      };
    });
  }

  async claim(player: string, setId: string): Promise<{ set: SetProgress; replayed: boolean }> {
    const before = (await this.status(player)).find((s) => s.id === setId);
    if (!before) throw new SetRejected("UNKNOWN_SET");
    if (before.claimed) return { set: before, replayed: true };
    if (!before.complete || before.reward < 1) throw new SetRejected("SET_INCOMPLETE");
    const ref = CollectionSets.ref(player, setId);
    const res = await this.exchange.execute({ type: "issueCoins", accountId: player, requestKey: ref, amount: before.reward, rewardRef: ref });
    if (!res.ok && res.code !== "DUPLICATE_REWARD") throw new Error(`set reward refused: ${res.code}`);
    return { set: { ...before, claimed: true }, replayed: !res.ok || Boolean(res.replayed) };
  }
}
