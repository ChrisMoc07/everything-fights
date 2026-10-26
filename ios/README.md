# Everything Fights for iPhone

Two parts:

| Folder | What it is | Where it builds |
| --- | --- | --- |
| `EverythingFightsKit/` | All game logic: catalog, scan recognition mapping, fighters, battles, battle effects timing, design system, progression (XP, quests, achievements, streaks, Gauntlet), flavor text + safety checks, collection book, API client, offline sync | Anywhere Swift runs (macOS, Linux, Windows). `swift test` runs 143 tests. |
| `App/` | The SwiftUI app: camera, Apple Vision, on-device language model, screens | Xcode on a Mac |

## Run the app on your iPhone (on a Mac)

1. Install Xcode from the App Store, and Homebrew from brew.sh.
2. In Terminal:
   ```
   brew install xcodegen
   cd ios/App
   xcodegen
   open EverythingFights.xcodeproj
   ```
3. In Xcode, click the **EverythingFights** project → **Signing & Capabilities** → choose your **Team** (your Apple ID works).
4. Plug in your iPhone, pick it at the top of Xcode, press **Run**.

## Connect it to your server

On the computer running the server (same Wi-Fi as the phone):

```
cd server
set HOST=0.0.0.0&& set DEV_LOGIN=1&& npm run dev        (Windows)
HOST=0.0.0.0 DEV_LOGIN=1 npm run dev                      (Mac)
```

In the app, **You** tab → Account & settings → Server → `http://<that computer's Wi-Fi IP>:3000`, then sign in with any player name.
Scans work offline; claims and trades wait and send when the server is reachable.

## What the app does

- **Looks:** dark, layered and alive: slow aurora backgrounds with film grain, glass panels,
  rarity underglow that breathes, holographic foil that follows the phone's tilt, springy
  buttons and rolling numbers. The 10 rules behind it are in [docs/design.md](../docs/design.md).
- **Scan:** camera or photo → on-device Vision labels → catalog type (with a confidence threshold, an
  "unknown" result, and a refusal for photos of people or documents).
- **Reveal:** the rarity color shows first and charges up (longer for rarer finds) with a rising
  haptic heartbeat, then a flash, a burst of sparks and the holographic card flipping in.
- **Card text:** written by Apple's on-device model on iOS 26 devices that support it; checked by a
  text guard; templates otherwise. Words only: stats and moves come from the catalog.
- **Collection book:** 5 sets, 30 types; missing slots glow by rarity; "discovered" and "owned"
  are separate, so selling never fakes progress. Each fighter shows what it beats and fears.
- **Battles:** automatic, deterministic, replayable; every type has the same stat budget and
  win rates stay between about 39% and 63% (tested). Playback has hit-stop, screen shake sized to
  the damage, flashes, floating numbers, a ghost HP bar, haptics, 2x speed and a recap (MVP,
  biggest hit, crits).
- **The Gauntlet:** climb floors against bigger rival teams; from floor 5 the lead rival counters
  your lead's element; one loss ends the run.
- **Progress:** trainer XP and levels, 3 daily quests (the same for everyone), 22 achievements,
  a daily scan streak and card frames unlocked by level (looks only, never power).
- **Market:** every fighter with price, 24h change and sparkline; top movers; price charts
  (4H to 30D) you can scrub; order book depth; buy/sell, cancel; offline orders become drafts.
- **Leaderboard:** top collectors on the server, with your own rank.
- **Sync:** every action has a fixed idempotency key, so a request whose answer was lost is safely
  retried; the server enforces the daily scan-claim limit.
- **Settings:** haptics on/off and battle speed; Reduce Motion turns shake, tilt and particles off.

## Newest

- **Rewards you can see land:** coins fly from the button to a wallet that counts up.
- **Card looks:** mastering a fighter unlocks finishes (Foil, Prism, Ink, Gold) and flares
  (Glimmer, Orbit, Stardust, Krackle) for its card. Pick them on its page.
- **Reveals that climb:** the orb steps up through the rarity colors, sometimes hanging before the
  last jump. Tap to skip.
- **Depth:** card photos sit behind the frame and shift as you tilt; tapping a slot grows it
  into its page (iOS 18); titles rise in letter by letter; the background flows (iOS 18 mesh).
- **League road** in the Arena, and NEW tags on finds you haven't opened.
- **Trades:** the ⇄ button on the Market tab. Offer coins and fighters for another player's,
  with a meter that shows whether the deal is fair at market prices. Accepting swaps both sides
  at once on the server. Tap anyone on the Arena ladder (or long-press an opponent) to see their
  binder: what they own, and what's new to you. The "ask for" picker lists their fighters first.
- **Arena seasons:** a new season every Monday. Play 3 fights to qualify; when it ends, collect
  coins for the league you finished in (40 in Bronze up to 700 in Champion).
- **Set bonuses:** own one of every fighter in a set and claim its bonus right on the Collection page.
- **Mastery:** every fight with a type earns it mastery XP: Rookie to Master, shown as stars on its
  page. Looks only, never stats.

## Before that

- **Daily reward:** a 7-day calendar on the home screen. Coins climb with your streak; day 7 pays 150.
- **Inbox:** the bell on the home screen. Trades that filled, rewards, and every Arena fight,
  including people who attacked your defense while you were away. Tap a fight to watch it.
- **Watchlist and price alerts:** star any fighter, set "tell me above/below X". Alerts pop
  as toasts when prices refresh.
- **Arena:** fight other players' defense teams. The server runs each battle and keeps Elo
  ratings across six leagues (Bronze to Champion); your phone replays the fight from the server's
  seed and shows "Verified" when it matches move for move. Defenses you lost or won while away
  replay from your side.
- **GPU foil:** a Metal shader draws the holographic layer (rainbow bands, glare, twinkling glints)
  that follows the gyroscope. Shockwaves ripple out on reveals, crits and knockouts.
- **Every move looks different:** slashes, embers, shield bubbles, healing motes, stun bolts,
  drain beams and more, colored by the attacker's element. Arenas are lit by both lead fighters.
- **Sound:** 22 effects synthesized in code (no audio files): rarer reveals get richer chords.
  Toggle in Settings; obeys the silent switch.
- **Hold a card:** spin any card around with your finger; the back is designed too.
- **Demo mode:** launch with `-demo YES` for a full game with no server. CI uses it to screenshot
  every screen (GitHub → Actions → a run → Artifacts → `iphone-screenshots`).

## Tests

- `EverythingFightsKit`: `swift test` (143 tests; five also run end-to-end against a real server
  when `EF_SERVER_URL` is set, including an Arena fight run by the server and replayed here to the
  identical event fingerprint, and a trade offer accepted and swapped on the server). Includes design-rule tests: text contrast, distinct rarity colors,
  ceremony scaling with rarity, haptic rate limits.
- `App`: `xcodebuild test` (or ⌘U in Xcode), including a check of the catalog's labels against
  the real Apple Vision taxonomy on the device's OS.
- Both run in GitHub Actions on every push (`.github/workflows/ci.yml`).
