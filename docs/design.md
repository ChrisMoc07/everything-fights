# Visual design: the 17 rules

How Everything Fights looks, sounds and feels, and why. The numbers live in code
(`EverythingFightsKit/Style.swift`, `Juice.swift`, `BattleFX.swift`, `Sound.swift`) and tests
check them, so the design can't quietly drift.

| # | Rule | Where it shows up | Numbers (tested) |
|---|------|-------------------|------------------|
| 1 | **One rarity color language.** Cool and muted for common, warming to gold for legendary. Players read it with no tutorial. | Underglow, slot glow, gems, reveal orb, foil tint, league crests | common grey → green → blue → violet → gold; every tier color clearly distinct |
| 2 | **Underglow.** Rare things sit on a pool of colored light that slowly breathes. Commons don't glow, so glow means something. | Collection slots, cards, battle tokens, toasts | radius 8 → 28 by tier; breath 3.2 s → 1.6 s (rarer breathes faster) |
| 3 | **Cards that feel physical.** A Metal shader draws the holographic foil: rainbow bands, a glare spot and tiny glints, all following the gyroscope. Hold a card to spin it around; the back is designed too. | Every card face, the "Hold this card" view | foil 0 → 1 by tier; max tilt 12°; glints twinkle with tilt and time |
| 4 | **Anticipation, then payoff.** The reveal shows the rarity color first and holds the tension, then a flash, a shockwave, sparks and the card flipping in. | Scan reveal | charge 0.5 s (common) → 2.2 s (legendary); particles 12 → 90 |
| 5 | **Hits you can feel.** Hit-stop, white flash, screen shake sized to the damage, floating numbers, a "ghost" HP bar draining behind the real one, a shockwave on crits and knockouts. | Battles | hit-stop 60–90 ms, flash 80 ms, shake 2–10 pt |
| 6 | **Every move has its own look.** Slashes, impact rings, embers, shield bubbles, healing motes, stun bolts, drain beams, focus auras, weaken chevrons, knockout dust, dodge whooshes. Attacks take the attacker's element color, so matchups read at a glance. | Battles | 11 effect shapes, all seen in real fights; none longer than 1 s |
| 7 | **Sound that matches the picture.** Every sound is synthesized in code: short soft-attack clicks, punchy hits, a chord for each reveal that gets richer with rarity. Mastered to one level, never clipping, mixes with music and obeys the silent switch. | Reveals, battles, trades, quests, tabs | 22 sounds; rarer reveals have more voices and last longer; peak ≤ 0.7, no clicks at start or end |
| 8 | **Haptics that mean one thing each.** The same pattern for the same event, matched to the animation's strength, never overused, and you can turn them off. | Reveals, hits, wins, trades, card flips | intensity 0.3 weak → 0.7 strong; after 10 hits in a row haptics drop to 50% |
| 9 | **Depth and light.** Near-black layered backgrounds with slow-moving color and fine grain, glass panels, soft colored shadows. Battles are lit by the two lead fighters' elements, with heat shimmer when fire leads. | Every screen | text contrast ≥ 7:1 on every background, battle backdrops included |
| 10 | **Type and motion.** Rounded heavy display type, monospaced numbers that roll when they change, springs everywhere (buttons squish to 0.94). Reduce Motion turns shake, tilt, shaders and particles into simple fades. | Buttons, cards, coins, HP, ratings | display 34 pt heavy rounded; spring 0.35 s, bounce 0.3 |

## Rules 11 to 17: what the best collection games do

From studying Pokémon TCG Pocket, Marvel Snap, Clash Royale, Brawl Stars, Hearthstone, gacha
reveals, Balatro, Apple's Human Interface Guidelines and the WWDC24 visual-effects session.

| # | Rule | Where it shows up | Numbers (tested) |
|---|------|-------------------|------------------|
| 11 | **Rewards travel.** A payout is a thing that moves: a spark where you tapped, coins arcing up to a wallet chip that drops in, then the number counts up. Layers are staggered so they read as one move. Bigger payouts send more coins, never a swarm. | Daily reward, set bonus, season reward, trades | spark 0 ms, coins 80 ms, count 140 ms; 3 → 18 coins on a log scale; whole thing under 1.5 s |
| 12 | **Mastery shows on the card (Marvel Snap style).** Fighting with a type unlocks finishes (Foil, Prism, Ink, Gold) and flares around the edge (Glimmer, Orbit, Stardust, Krackle). You pick per fighter. Looks only. | Card page, reveal, hold-a-card | each unlock tied to a mastery level 1-5; locked ones can't be worn even if saved |
| 13 | **Color before the card, and it climbs.** The reveal orb starts grey and steps up through the rarity colors to the real one, faster each step, with a haptic tap and rising sound per step. Sometimes it hangs on the tier below and shivers before the last jump; sometimes a common pulses green and falls back. The result is fixed first; this is only theater. Tap to skip. | Scan reveal | never skips a tier going up; hang 35% of rare+ reveals, tease 25% of commons; the card always comes after the last color |
| 14 | **Depth inside the card.** The photo sits behind the frame: it slides against the tilt while the emblem floats above it. | Every tilting card | 7 pt of parallax at full tilt |
| 15 | **Titles arrive.** Big words (VICTORY, NEW DISCOVERY) rise in letter by letter with iOS 18's text renderer. | Battle result, reveal | each letter starts within the first 60% of 0.9 s |
| 16 | **One object, not a jump cut.** The slot you tap grows into its page (iOS 18 zoom transition); market movers snap into place and lean away as they scroll off-center. | Collection → card page, top movers | movers scale 0.9 and turn up to 18° off-center |
| 17 | **Show the road.** Leagues are a road you climb with your marker on it and what each stop pays. New finds wear a NEW tag until you open them, and the Collection tab counts them. | Arena, Collection | NEW clears the moment you open the page |

Also from the research: buttons respond on touch-down, popups never pile up at launch (badges
instead), every animation can be skipped or turned off with Reduce Motion, and Liquid Glass
(iOS 26) is kept for controls floating over content, never behind text.

Rules that apply to all of them:

- Rarity never changes power, so the visuals never suggest it does: no "power glow" on stats.
- Respect **Reduce Motion** and the in-app switches for haptics and sound.
- Rarity cues stay small on the card face (a gem), so the photo and stats keep the space.

## See it without a Mac

Every push runs the app in the iOS Simulator in demo mode (`-demo YES`) and screenshots each
screen. The images are on the GitHub Actions run page under **Artifacts → iphone-screenshots**.

## Sources

- Reward moments (staggered 0/80/140 ms layers, rewards travel to where they're stored): [The reward moment is the product](https://dev.to/patilrb/the-reward-moment-is-the-product-43h6)
- Card finishes and flares unlocked by progress: [Marvel Snap: Infinity Splits and Frame Breaks](https://snap.fan/guides/infinity-splits-and-frame-breaks-guide/)
- Color before information, fake-outs, skipping routine reveals: [Gacha pull reveal color culture](https://hostedgg.com/blog/gacha-pull-reveal-color-culture)
- Tap-to-upgrade reveals: [Brawl Stars Starr Drops explained](https://clutchpoints.com/gaming/brawl-stars-starr-drops-explained)
- Face-down cards with rarity glow, NEW tags: [Hearthstone card packs](https://hearthstone.wiki.gg/wiki/Card_packs)
- Immersive full-screen card art: [Immersive Cards in Pokémon TCG Pocket](https://pocketcards.net/blog/immersive-cards-3d-art-pokemon-tcg-pocket)
- One-handed layout, one popup at launch, color meanings, fast/slow opens: [Clash Royale UX breakdown](https://www.therookies.co/blog/education/game-design-ux-best-practices-detailed-breakdown-of-clash-royale)
- Motion must be brief, precise and skippable: [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- Dark interfaces, 7:1 contrast for small text: [Apple HIG: Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode)
- scrollTransition, visualEffect, MeshGradient, TextRenderer: [WWDC24: Create custom visual effects with SwiftUI](https://wwdcnotes.com/documentation/wwdc24-10151-create-custom-visual-effects-with-swiftui/)
- Liquid Glass for controls, not content: [Liquid Glass in SwiftUI](https://theswiftk.it.com/blog/liquid-glass-ui-swiftui-ios-26-tutorial)
- Per-glyph text animation: [Dynamic text effects with TextRenderer](https://fatbobman.com/en/posts/creating-stunning-dynamic-text-effects-with-textrender/)

- Game feel ("juice"): easing, hit-stop, shake, particles, punchy sound effects: [Squeezing more juice out of your game design](https://www.gamedeveloper.com/design/squeezing-more-juice-out-of-your-game-design-)
- Card-opening feedback, glowing affordances: [Design critique: Pokémon TCG Pocket](https://ixd.prattsi.org/2025/09/design-critique-pokemon-tcg-pocket-android-app/)
- Holographic card effects (tilt, glare, rarity-specific foil): [pokemon-cards-css write-up](https://www.gigazine.net/gsc_news/en/20250902-pokemon-cards-css)
- Metal shaders in SwiftUI (colorEffect, distortionEffect, time from a timeline): [Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftui/how-to-add-metal-shaders-to-swiftui-views-using-layer-effects), [Sparkling shiny things with Metal and SwiftUI](https://uvolchyk.me/blog/sparkling-shiny-things-with-metal-and-swiftui), [SwiftUIShaders](https://github.com/krispuckett/SwiftUIShaders)
- Game feel numbers (hit-stop, flash, shake, haptic fatigue): [Where does game feel come from](https://eastondev.com/blog/en/posts/dev/20260521-game-feedback-feel/)
- Reveal pacing and rarity colors: [Gacha pull reveal color culture](https://hostedgg.com/blog/gacha-pull-reveal-color-culture)
- Haptics: [Apple HIG, Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics)
- Card readability: [Card frames: Shadowverse and Hearthstone](https://tiny.write.as/itsphos4/card-frames-part-2-shadowverse-and-hearthstone)
