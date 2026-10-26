-- Push notifications: phones to send to, and what we've sent (or still need to).
CREATE TABLE device_tokens (
  token       text PRIMARY KEY,           -- APNs device token, hex
  player_id   text NOT NULL,
  sandbox     boolean NOT NULL DEFAULT false,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX device_tokens_by_player ON device_tokens (player_id);

CREATE TABLE notifications (
  id          bigserial PRIMARY KEY,
  player_id   text NOT NULL,
  kind        text NOT NULL,
  title       text NOT NULL,
  body        text NOT NULL,
  data        jsonb NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now(),
  sent_at     timestamptz,
  attempts    integer NOT NULL DEFAULT 0,
  last_error  text
);
CREATE INDEX notifications_unsent ON notifications (id) WHERE sent_at IS NULL;
