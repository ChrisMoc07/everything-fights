import { connect, type ClientHttp2Session } from "node:http2";
import { createPrivateKey, sign, type KeyObject } from "node:crypto";

export interface PushMessage {
  token: string;
  sandbox: boolean;
  title: string;
  body: string;
  data: Record<string, unknown>;
  badge?: number;
}

/** What happened to one push. "gone" means the token is dead and should be forgotten. */
export type PushResult = { ok: true } | { ok: false; gone: boolean; reason: string };

export interface Pusher {
  send(m: PushMessage): Promise<PushResult>;
}

export interface ApnsConfig {
  keyId: string;
  teamId: string;
  /** Contents of the .p8 file from the Apple developer site. */
  key: string;
  topic: string;
}

const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");

/** The short-lived ES256 token APNs wants in every request. Apple asks for a new one at most hourly. */
export function apnsJwt(cfg: { keyId: string; teamId: string }, key: KeyObject, nowSec: number): string {
  const head = b64({ alg: "ES256", kid: cfg.keyId });
  const claims = b64({ iss: cfg.teamId, iat: nowSec });
  const sig = sign("sha256", Buffer.from(`${head}.${claims}`), { key, dsaEncoding: "ieee-p1363" }).toString("base64url");
  return `${head}.${claims}.${sig}`;
}

/** The JSON body APNs expects. */
export function apnsPayload(m: PushMessage): string {
  return JSON.stringify({
    aps: { alert: { title: m.title, body: m.body }, sound: "default", ...(m.badge !== undefined ? { badge: m.badge } : {}) },
    ...m.data,
  });
}

/** Sends to Apple over HTTP/2, one connection per environment, reused. */
export class ApnsPusher implements Pusher {
  private readonly key: KeyObject;
  private jwt = "";
  private jwtAt = 0;
  private sessions = new Map<boolean, ClientHttp2Session>();

  constructor(private readonly cfg: ApnsConfig) {
    this.key = createPrivateKey(cfg.key);
  }

  private token(): string {
    const now = Math.floor(Date.now() / 1000);
    if (now - this.jwtAt > 50 * 60) {
      this.jwt = apnsJwt(this.cfg, this.key, now);
      this.jwtAt = now;
    }
    return this.jwt;
  }

  private session(sandbox: boolean): ClientHttp2Session {
    const open = this.sessions.get(sandbox);
    if (open && !open.closed && !open.destroyed) return open;
    const s = connect(sandbox ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com");
    s.on("error", () => this.sessions.delete(sandbox));
    s.on("close", () => this.sessions.delete(sandbox));
    this.sessions.set(sandbox, s);
    return s;
  }

  send(m: PushMessage): Promise<PushResult> {
    return new Promise((resolve) => {
      const req = this.session(m.sandbox).request({
        ":method": "POST",
        ":path": `/3/device/${m.token}`,
        authorization: `bearer ${this.token()}`,
        "apns-topic": this.cfg.topic,
        "apns-push-type": "alert",
        "content-type": "application/json",
      });
      let status = 0;
      let body = "";
      req.setTimeout(10_000, () => req.close());
      req.on("response", (h) => (status = Number(h[":status"])));
      req.on("data", (c) => (body += c));
      req.on("end", () => {
        if (status === 200) return resolve({ ok: true });
        const reason = (() => {
          try {
            return (JSON.parse(body) as { reason?: string }).reason ?? `HTTP ${status}`;
          } catch {
            return `HTTP ${status}`;
          }
        })();
        resolve({ ok: false, gone: status === 410 || reason === "BadDeviceToken" || reason === "Unregistered", reason });
      });
      req.on("error", (e) => resolve({ ok: false, gone: false, reason: e.message }));
      req.end(apnsPayload(m));
    });
  }

  close() {
    for (const s of this.sessions.values()) s.close();
  }
}
