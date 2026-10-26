import type { Db } from "../db/db.js";
import type { Pusher } from "./apns.js";

export type NotificationKind = "offer" | "offer_accepted" | "defended" | "season";

interface Row {
  id: number;
  player_id: string;
  title: string;
  body: string;
  data: Record<string, unknown>;
  attempts: number;
}

const MAX_ATTEMPTS = 5;

/**
 * Notifications are written to a table first, then sent. If the server dies in between,
 * the next flush sends them; nothing is lost and a sent one is never sent again.
 * Without a pusher (no APNs key) they're kept and marked sent with nothing to send to.
 */
export class Notifier {
  private flushing: Promise<void> | null = null;

  constructor(
    private readonly db: Db,
    private readonly pusher: Pusher | null,
  ) {}

  async registerDevice(player: string, token: string, sandbox: boolean) {
    await this.db.query(
      `INSERT INTO device_tokens (token, player_id, sandbox, updated_at) VALUES ($1, $2, $3, now())
       ON CONFLICT (token) DO UPDATE SET player_id = EXCLUDED.player_id, sandbox = EXCLUDED.sandbox, updated_at = now()`,
      [token, player, sandbox],
    );
  }

  async forgetDevice(player: string, token: string) {
    await this.db.query("DELETE FROM device_tokens WHERE token = $1 AND player_id = $2", [token, player]);
  }

  /** Queue one, then try to send in the background. */
  async notify(player: string, kind: NotificationKind, title: string, body: string, data: Record<string, unknown> = {}) {
    await this.db.query("INSERT INTO notifications (player_id, kind, title, body, data) VALUES ($1, $2, $3, $4, $5)", [
      player,
      kind,
      title,
      body,
      JSON.stringify({ kind, ...data }),
    ]);
    void this.flush();
  }

  /** Sends everything waiting. Safe to call any time; overlapping calls share one run. */
  flush(): Promise<void> {
    this.flushing ??= this.run().finally(() => (this.flushing = null));
    return this.flushing;
  }

  private async run() {
    const { rows } = await this.db.query<Row>(
      "SELECT id, player_id, title, body, data, attempts FROM notifications WHERE sent_at IS NULL AND attempts < $1 ORDER BY id LIMIT 200",
      [MAX_ATTEMPTS],
    );
    for (const n of rows) {
      const devices = await this.db.query<{ token: string; sandbox: boolean }>(
        "SELECT token, sandbox FROM device_tokens WHERE player_id = $1",
        [n.player_id],
      );
      let failed: string | null = null;
      if (this.pusher) {
        for (const d of devices.rows) {
          const r = await this.pusher.send({ token: d.token, sandbox: d.sandbox, title: n.title, body: n.body, data: n.data });
          if (r.ok) continue;
          if (r.gone) await this.db.query("DELETE FROM device_tokens WHERE token = $1", [d.token]);
          else failed = r.reason;
        }
      }
      if (failed) {
        await this.db.query("UPDATE notifications SET attempts = attempts + 1, last_error = $2 WHERE id = $1", [n.id, failed]);
      } else {
        await this.db.query("UPDATE notifications SET sent_at = now(), attempts = attempts + 1 WHERE id = $1", [n.id]);
      }
    }
  }
}
