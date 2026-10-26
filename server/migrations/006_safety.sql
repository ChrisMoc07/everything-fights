-- Players can block each other and report bad behaviour.
CREATE TABLE player_blocks (
  blocker     text NOT NULL,
  blocked     text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker, blocked),
  CHECK (blocker <> blocked)
);

CREATE TABLE reports (
  id          bigserial PRIMARY KEY,
  reporter    text NOT NULL,
  reported    text NOT NULL,
  reason      text NOT NULL CHECK (reason IN ('scam', 'offensive', 'cheating', 'other')),
  offer_id    bigint,
  detail      text NOT NULL DEFAULT '' CHECK (length(detail) <= 500),
  created_at  timestamptz NOT NULL DEFAULT now(),
  CHECK (reporter <> reported)
);
CREATE INDEX reports_by_reported ON reports (reported, created_at DESC);
