-- Arena: asynchronous player-vs-player. Each player sets a defense team; others attack it.
-- The server runs every battle (with a seed it picks) and keeps Elo ratings.

CREATE TABLE arena_players (
  player_id  text PRIMARY KEY,
  rating     integer NOT NULL,
  wins       integer NOT NULL DEFAULT 0,
  losses     integer NOT NULL DEFAULT 0,
  draws      integer NOT NULL DEFAULT 0,
  defense    text[] NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (cardinality(defense) BETWEEN 1 AND 3)
);
CREATE INDEX arena_players_by_rating ON arena_players (rating DESC, player_id);

CREATE TABLE arena_battles (
  id              bigserial PRIMARY KEY,
  attacker        text NOT NULL,
  request_key     text NOT NULL,
  defender        text NOT NULL,
  attacker_team   text[] NOT NULL,
  defender_team   text[] NOT NULL,
  seed            text NOT NULL,           -- decimal uint64, chosen by the server
  winner          text CHECK (winner IN ('attacker', 'defender')),  -- null = draw
  rounds          integer NOT NULL,
  events_hash     text NOT NULL,
  attacker_before integer NOT NULL,
  attacker_after  integer NOT NULL,
  defender_before integer NOT NULL,
  defender_after  integer NOT NULL,
  created_at      timestamptz NOT NULL,
  UNIQUE (attacker, request_key),
  CHECK (attacker <> defender)
);
CREATE INDEX arena_battles_by_attacker ON arena_battles (attacker, created_at DESC);
CREATE INDEX arena_battles_by_defender ON arena_battles (defender, created_at DESC);
