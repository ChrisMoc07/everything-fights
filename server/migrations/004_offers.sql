-- Direct trade offers between players, settled by the engine's swap command.

-- Swap ledger rows: coins that moved between two players in one swap.
ALTER TABLE ledger_entries ADD COLUMN swap_id text;

DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'ledger_entries'::regclass AND contype = 'c' LOOP
    EXECUTE format('ALTER TABLE ledger_entries DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;

ALTER TABLE ledger_entries
  ADD CONSTRAINT ledger_reason CHECK (reason IN ('issuance', 'trade_buyer', 'trade_seller', 'trade_fee', 'swap')),
  ADD CONSTRAINT ledger_issuance_has_ref CHECK ((reason = 'issuance') = (reward_ref IS NOT NULL)),
  ADD CONSTRAINT ledger_trade_has_id CHECK ((reason IN ('trade_buyer', 'trade_seller', 'trade_fee')) = (trade_id IS NOT NULL)),
  ADD CONSTRAINT ledger_swap_has_id CHECK ((reason = 'swap') = (swap_id IS NOT NULL));

CREATE INDEX ledger_by_swap ON ledger_entries (swap_id) WHERE swap_id IS NOT NULL;

-- Same rule as trades: a swap's coin rows sum to zero, checked at commit.
CREATE FUNCTION check_swap_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE s bigint;
BEGIN
  IF NEW.swap_id IS NOT NULL THEN
    SELECT COALESCE(sum(delta), 0) INTO s FROM ledger_entries WHERE swap_id = NEW.swap_id;
    IF s <> 0 THEN
      RAISE EXCEPTION 'ledger for swap % sums to %, not 0', NEW.swap_id, s;
    END IF;
  END IF;
  RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER ledger_swap_balanced
  AFTER INSERT ON ledger_entries
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW EXECUTE FUNCTION check_swap_balanced();

-- give/want are {"coins": n, "fighters": {"mug": 2}}. Nothing is locked while an offer is
-- open; the swap checks both sides have it at the moment it's accepted.
CREATE TABLE trade_offers (
  id           bigserial PRIMARY KEY,
  from_player  text NOT NULL,
  to_player    text NOT NULL,
  request_key  text NOT NULL,
  give         jsonb NOT NULL,
  want         jsonb NOT NULL,
  note         text NOT NULL DEFAULT '',
  status       text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'accepted', 'declined', 'canceled')),
  created_at   timestamptz NOT NULL,
  expires_at   timestamptz NOT NULL,
  resolved_at  timestamptz,
  UNIQUE (from_player, request_key),
  CHECK (from_player <> to_player),
  CHECK (length(note) <= 140)
);
CREATE INDEX trade_offers_to ON trade_offers (to_player, id DESC);
CREATE INDEX trade_offers_from ON trade_offers (from_player, id DESC);
