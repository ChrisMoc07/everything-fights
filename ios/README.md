# Everything Fights for iPhone

Two parts:

| Folder | What it is | Where it builds |
| --- | --- | --- |
| `EverythingFightsKit/` | All game logic: catalog, scan recognition mapping, fighters, battles, flavor text + safety checks, collection book, API client, offline sync | Anywhere Swift runs (macOS, Linux, Windows). `swift test` runs 45 tests. |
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

In the app, **Profile** tab → Server → `http://<that computer's Wi-Fi IP>:3000`, then sign in with any player name.
Scans work offline; claims and trades wait and send when the server is reachable.

## What the app does

- **Scan:** camera or photo → on-device Vision labels → catalog type (with a confidence threshold, an
  "unknown" result, and a refusal for photos of people or documents) → reveal animation.
- **Card text:** written by Apple's on-device model on iOS 26 devices that support it; checked by a
  text guard; templates otherwise. Words only: stats and moves come from the catalog.
- **Collection book:** 5 sets, 30 types; missing slots glow by rarity (legendary pulses);
  "discovered" and "owned" are separate, so selling never fakes progress.
- **Battles:** automatic, deterministic, replayable; every type has the same stat budget and
  win rates across the catalog stay between about 39% and 63% (tested).
- **Market:** live order book, buy/sell, cancel; orders made offline become drafts you confirm later.
- **Sync:** every action has a fixed idempotency key, so a request whose answer was lost is safely
  retried; the server enforces the daily scan-claim limit.

## Tests

- `EverythingFightsKit`: `swift test` (45 tests; one also runs end-to-end against a real server
  when `EF_SERVER_URL` is set).
- `App`: `xcodebuild test` (or ⌘U in Xcode), including a check of the catalog's labels against
  the real Apple Vision taxonomy on the device's OS.
- Both run in GitHub Actions on every push (`.github/workflows/ci.yml`).
