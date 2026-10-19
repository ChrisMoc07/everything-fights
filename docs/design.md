# Visual design: the 10 rules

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

Rules that apply to all ten:

- Rarity never changes power, so the visuals never suggest it does: no "power glow" on stats.
- Respect **Reduce Motion** and the in-app switches for haptics and sound.
- Rarity cues stay small on the card face (a gem), so the photo and stats keep the space.

## See it without a Mac

Every push runs the app in the iOS Simulator in demo mode (`-demo YES`) and screenshots each
screen. The images are on the GitHub Actions run page under **Artifacts → iphone-screenshots**.

## Sources

- Game feel ("juice"): easing, hit-stop, shake, particles, punchy sound effects: [Squeezing more juice out of your game design](https://www.gamedeveloper.com/design/squeezing-more-juice-out-of-your-game-design-)
- Card-opening feedback, glowing affordances: [Design critique: Pokémon TCG Pocket](https://ixd.prattsi.org/2025/09/design-critique-pokemon-tcg-pocket-android-app/)
- Holographic card effects (tilt, glare, rarity-specific foil): [pokemon-cards-css write-up](https://www.gigazine.net/gsc_news/en/20250902-pokemon-cards-css)
- Metal shaders in SwiftUI (colorEffect, distortionEffect, time from a timeline): [Hacking with Swift](https://www.hackingwithswift.com/quick-start/swiftui/how-to-add-metal-shaders-to-swiftui-views-using-layer-effects), [Sparkling shiny things with Metal and SwiftUI](https://uvolchyk.me/blog/sparkling-shiny-things-with-metal-and-swiftui), [SwiftUIShaders](https://github.com/krispuckett/SwiftUIShaders)
- Game feel numbers (hit-stop, flash, shake, haptic fatigue): [Where does game feel come from](https://eastondev.com/blog/en/posts/dev/20260521-game-feedback-feel/)
- Reveal pacing and rarity colors: [Gacha pull reveal color culture](https://hostedgg.com/blog/gacha-pull-reveal-color-culture)
- Haptics: [Apple HIG, Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics)
- Card readability: [Card frames: Shadowverse and Hearthstone](https://tiny.write.as/itsphos4/card-frames-part-2-shadowverse-and-hearthstone)
