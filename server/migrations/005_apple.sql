-- Sign in with Apple. Apple gives us a stable user id ("sub") per app; we link it to the
-- player name the person picked on first sign-in.
CREATE TABLE apple_accounts (
  apple_sub   text PRIMARY KEY,
  player_id   text NOT NULL UNIQUE,
  created_at  timestamptz NOT NULL DEFAULT now()
);
