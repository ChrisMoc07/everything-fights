-- Everything Fights exchange: authoritative storage.
-- Mirrors docs/matching-rules.md. The database enforces what it can on its own
-- (ranges, reservation limits, balanced trades); the engine enforces the rest,
-- and the reconciliation views below catch anything that slips through.

-- ------------------------------------------------------------------ accounts

CREATE TABLE accounts (
  id          text PRIMARY KEY CHECK (length(id) BETWEEN 1 AND 128),
  kind        text NOT NULL DEFAULT 'player' CHECK (kind IN ('player', 'system')),
  status      text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  -- system accounts (fees) are named SYSTEM_*; players can never take that prefix
  CHECK ((kind = 'system') = (id LIKE 'SYSTEM\_%'))
);

CREATE TABLE coin_balances (
  account_id  text PRIMARY KEY REFERENCES accounts(id),
  owned       bigint NOT NULL DEFAULT 0 CHECK (owned >= 0),
  reserved    bigint NOT NULL DEFAULT 0 CHECK (reserved >= 0),
  CHECK (reserved <= owned)
);

-- ------------------------------------------------------------------ markets and inventory

CREATE TABLE markets (
  market            text PRIMARY KEY,
  fighter_type      text NOT NULL CHECK (fighter_type ~ '^[a-z][a-z0-9_]{0,48}$'),
  gameplay_version  integer NOT NULL CHECK (gameplay_version BETWEEN 1 AND 99999),
  trading_enabled   boolean NOT NULL DEFAULT false,
  created_at        timestamptz NOT NULL DEFAULT now(),
  UNIQUE (fighter_type, gameplay_version),
  -- the name IS the type + version, so v1 and v2 can never share a market
  CHECK (market = fighter_type || '_v' || gameplay_version)
);

CREATE TABLE inventory (
  account_id  text NOT NULL REFERENCES accounts(id),
  market      text NOT NULL REFERENCES markets(market),
  owned       integer NOT NULL DEFAULT 0 CHECK (owned >= 0),
  reserved    integer NOT NULL DEFAULT 0 CHECK (reserved >= 0),
  PRIMARY KEY (account_id, market),
  CHECK (reserved <= owned)
);

-- ------------------------------------------------------------------ sequencer

-- One row. Every exchange command does SELECT ... FOR UPDATE on it first, which
-- serializes commands (the "single matching authority") and hands out sequence numbers.
CREATE TABLE sequencer (
  id        smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  next_seq  bigint NOT NULL DEFAULT 1 CHECK (next_seq >= 1),
  next_event_id bigint NOT NULL DEFAULT 1 CHECK (next_event_id >= 1)
);
INSERT INTO sequencer DEFAULT VALUES;

-- ------------------------------------------------------------------ orders and trades

CREATE TABLE orders (
  id             text PRIMARY KEY,
  seq            bigint NOT NULL UNIQUE,
  account_id     text NOT NULL REFERENCES accounts(id),
  market         text NOT NULL REFERENCES markets(market),
  side           text NOT NULL CHECK (side IN ('buy', 'sell')),
  limit_price    bigint NOT NULL CHECK (limit_price BETWEEN 1 AND 1000000),
  original_qty   integer NOT NULL CHECK (original_qty BETWEEN 1 AND 10000),
  remaining_qty  integer NOT NULL CHECK (remaining_qty >= 0),
  state          text NOT NULL CHECK (state IN ('open', 'partially_filled', 'filled', 'canceled', 'expired')),
  request_key    text NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (remaining_qty <= original_qty),
  -- state and quantities must agree
  CHECK ((state = 'filled') = (remaining_qty = 0)),
  CHECK (state <> 'open' OR remaining_qty = original_qty),
  CHECK (state <> 'partially_filled' OR (remaining_qty > 0 AND remaining_qty < original_qty)),
  UNIQUE (account_id, request_key)
);

-- Rebuilding the in-memory book after a restart reads only live orders, in priority order.
CREATE INDEX orders_live_book
  ON orders (market, side, limit_price, seq)
  WHERE state IN ('open', 'partially_filled');

CREATE INDEX orders_by_account ON orders (account_id, created_at DESC);

CREATE TABLE trades (
  id             text PRIMARY KEY,
  seq            bigint NOT NULL,
  market         text NOT NULL REFERENCES markets(market),
  buy_order_id   text NOT NULL REFERENCES orders(id),
  sell_order_id  text NOT NULL REFERENCES orders(id),
  buyer_id       text NOT NULL REFERENCES accounts(id),
  seller_id      text NOT NULL REFERENCES accounts(id),
  price          bigint NOT NULL CHECK (price BETWEEN 1 AND 1000000),
  quantity       integer NOT NULL CHECK (quantity >= 1),
  fee            bigint NOT NULL CHECK (fee >= 0),
  executed_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (buyer_id <> seller_id),          -- no self-trades
  CHECK (buy_order_id <> sell_order_id),
  CHECK (fee <= price * quantity)
);

CREATE INDEX trades_by_market ON trades (market, seq DESC);

-- ------------------------------------------------------------------ ledger

CREATE TABLE issuance_events (
  reward_ref       text PRIMARY KEY,      -- unique claim id: the same reward can never mint twice
  seq              bigint NOT NULL,
  account_id       text NOT NULL REFERENCES accounts(id),
  kind             text NOT NULL CHECK (kind IN ('coins', 'units')),
  market           text REFERENCES markets(market),
  amount           bigint NOT NULL CHECK (amount >= 1),
  reason           text NOT NULL,
  catalog_version  text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind = 'units') = (market IS NOT NULL))
);

CREATE TABLE ledger_entries (
  id          bigint PRIMARY KEY,
  seq         bigint NOT NULL,
  account_id  text NOT NULL REFERENCES accounts(id),
  delta       bigint NOT NULL,
  reason      text NOT NULL CHECK (reason IN ('issuance', 'trade_buyer', 'trade_seller', 'trade_fee')),
  trade_id    text REFERENCES trades(id),
  reward_ref  text REFERENCES issuance_events(reward_ref),
  CHECK ((reason = 'issuance') = (reward_ref IS NOT NULL)),
  CHECK ((reason = 'issuance') = (trade_id IS NULL))
);

CREATE INDEX ledger_by_trade ON ledger_entries (trade_id) WHERE trade_id IS NOT NULL;
CREATE INDEX ledger_by_account ON ledger_entries (account_id, seq);

-- A trade's coin entries must sum to zero. Checked at COMMIT, so a transaction
-- that writes half a trade cannot commit at all.
CREATE FUNCTION check_trade_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s bigint;
BEGIN
  IF NEW.trade_id IS NOT NULL THEN
    SELECT COALESCE(sum(delta), 0) INTO s FROM ledger_entries WHERE trade_id = NEW.trade_id;
    IF s <> 0 THEN
      RAISE EXCEPTION 'ledger for trade % sums to %, not 0', NEW.trade_id, s;
    END IF;
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER ledger_trade_balanced
  AFTER INSERT ON ledger_entries
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION check_trade_balanced();

-- ------------------------------------------------------------------ idempotency and outbox

CREATE TABLE request_log (
  account_id   text NOT NULL,
  request_key  text NOT NULL CHECK (length(request_key) BETWEEN 1 AND 128),
  fingerprint  text NOT NULL,         -- canonical JSON of the command
  result       jsonb NOT NULL,        -- returned verbatim on a retry
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, request_key)
);

CREATE TABLE outbox (
  event_id      bigint PRIMARY KEY,   -- consumers dedupe on this
  seq           bigint NOT NULL,
  type          text NOT NULL,
  payload       jsonb NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  published_at  timestamptz
);

CREATE INDEX outbox_unpublished ON outbox (event_id) WHERE published_at IS NULL;

-- ------------------------------------------------------------------ reconciliation views
-- Each view returns rows only when something is wrong. A healthy database returns nothing.

CREATE VIEW recon_coin_supply AS
SELECT b.total AS held, i.total AS issued
FROM (SELECT COALESCE(sum(owned), 0) AS total FROM coin_balances) b,
     (SELECT COALESCE(sum(amount), 0) AS total FROM issuance_events WHERE kind = 'coins') i
WHERE b.total <> i.total;

CREATE VIEW recon_unit_supply AS
SELECT m.market, COALESCE(h.total, 0) AS held, COALESCE(i.total, 0) AS issued
FROM markets m
LEFT JOIN (SELECT market, sum(owned) AS total FROM inventory GROUP BY market) h USING (market)
LEFT JOIN (SELECT market, sum(amount) AS total FROM issuance_events WHERE kind = 'units' GROUP BY market) i USING (market)
WHERE COALESCE(h.total, 0) <> COALESCE(i.total, 0);

CREATE VIEW recon_coin_reservations AS
SELECT c.account_id, c.reserved, COALESCE(o.locked, 0) AS locked_by_orders
FROM coin_balances c
LEFT JOIN (
  SELECT account_id, sum(limit_price * remaining_qty) AS locked
  FROM orders WHERE side = 'buy' AND state IN ('open', 'partially_filled')
  GROUP BY account_id
) o USING (account_id)
WHERE c.reserved <> COALESCE(o.locked, 0);

CREATE VIEW recon_unit_reservations AS
SELECT i.account_id, i.market, i.reserved, COALESCE(o.locked, 0) AS locked_by_orders
FROM inventory i
LEFT JOIN (
  SELECT account_id, market, sum(remaining_qty) AS locked
  FROM orders WHERE side = 'sell' AND state IN ('open', 'partially_filled')
  GROUP BY account_id, market
) o USING (account_id, market)
WHERE i.reserved <> COALESCE(o.locked, 0);

CREATE VIEW recon_ledger_balances AS
SELECT c.account_id, c.owned, COALESCE(l.total, 0) AS from_ledger
FROM coin_balances c
LEFT JOIN (SELECT account_id, sum(delta) AS total FROM ledger_entries GROUP BY account_id) l USING (account_id)
WHERE c.owned <> COALESCE(l.total, 0);

CREATE VIEW recon_crossed_books AS
SELECT b.market, b.best_bid, a.best_ask
FROM (SELECT market, max(limit_price) AS best_bid FROM orders
      WHERE side = 'buy' AND state IN ('open', 'partially_filled') GROUP BY market) b
JOIN (SELECT market, min(limit_price) AS best_ask FROM orders
      WHERE side = 'sell' AND state IN ('open', 'partially_filled') GROUP BY market) a USING (market)
WHERE b.best_bid >= a.best_ask;
