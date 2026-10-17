-- Service layer: durable command log, sessions.

-- Every command the engine processed (accepted or rejected), in order.
-- This is the source of truth: replaying it rebuilds the engine exactly.
-- All projection tables (balances, orders, trades, ...) are written in the
-- same transaction as the command's row, so they can never disagree after commit.
CREATE TABLE command_log (
  id          bigint PRIMARY KEY,                 -- 1, 2, 3, ... no gaps
  account_id  text NOT NULL,
  request_key text NOT NULL,
  command     jsonb NOT NULL,
  result      jsonb NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (account_id, request_key)
);

-- Login sessions. Only a SHA-256 of the token is stored.
CREATE TABLE sessions (
  token_hash  text PRIMARY KEY,
  account_id  text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL
);
CREATE INDEX sessions_by_account ON sessions (account_id);

ALTER TABLE sequencer ADD COLUMN last_command_id bigint NOT NULL DEFAULT 0;
