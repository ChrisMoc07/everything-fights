# Putting the server online

The server is one Docker image. It needs a Postgres database and a few settings.

## 1. A database (free)

Make a free Postgres at [neon.tech](https://neon.tech) (or Supabase). Copy the connection
string. It looks like `postgres://user:pass@host/dbname?sslmode=require`.
Tables are created automatically on first start.

## 2. Fly.io

Install the Fly command line tool, then from the repo root:

```
fly auth login
fly launch --no-deploy --copy-config
fly secrets set DATABASE_URL="postgres://...your neon string..."
fly secrets set ADMIN_KEY="any long random string, 16+ characters"
fly deploy
```

`fly.toml` already points at `server/Dockerfile`, health-checks `/readyz`, and sets
`APPLE_BUNDLE_ID`. Your server is then at `https://everything-fights.fly.dev`
(or whatever name Fly gave it). Put that address in the app under You → Settings → Server.

## Settings

| Variable | What it does |
| --- | --- |
| `DATABASE_URL` | Postgres connection string. Without it the server uses an embedded database in `./data`. |
| `APPLE_BUNDLE_ID` | Turns on Sign in with Apple for this app id. |
| `ADMIN_KEY` | Turns on `/v1/admin/*` (16+ characters). |
| `DEV_LOGIN` | `1` allows logging in as any name. **Never on a public server.** |
| `TRUST_PROXY` | `1` behind a load balancer (set in the image). |
| `FEE_BPS` | Seller fee in basis points (default 0). |
| `SCAN_CLAIMS_PER_DAY` | Scan claims per player per day (default 12). |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_KEY` | Push notifications (see below). |

## Checks

- `GET /healthz`: the process is up.
- `GET /readyz`: it can reach the database. Fly restarts the machine if this fails.

## Push notifications

Needs a paid Apple developer account. In the Apple developer site make an APNs key (.p8),
then:

```
fly secrets set APNS_KEY_ID=ABC123 APNS_TEAM_ID=XYZ789 APNS_KEY="$(cat AuthKey_ABC123.p8)"
```

Without these the server still records notifications; it just doesn't send them.

## Run the same image locally

```
docker build -f server/Dockerfile -t everything-fights .
docker run -p 8080:8080 -e DATABASE_URL=pglite:memory -e DEV_LOGIN=1 everything-fights
```
