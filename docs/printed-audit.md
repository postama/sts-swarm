# Printed component audit & rules rulings

This document tracks verification of the Rust simulator's catalog definitions
([`sim/data/board_game_catalog.json`](../sim/data/board_game_catalog.json) and
`spire_core`) against official printed *Slay the Spire: The Board Game* sources
(physical cards/components, official
[rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
+ errata, and Contention Games' official *Slay the Spire: TBG Companion* /
compendium card images), along with durable rulebook rulings, component
assumptions, and open rulings.

Do not duplicate audit status in Rust module comments; update this file instead.

## Status legend

- `verified` — checked against a primary official printed source (record exact source/printing).
- `partial` — partially checked (e.g., rulebook FAQ/example or Japanese transcription only; full English printed face still pending).
- `pending` — not yet checked against a primary official printed source.
- `discrepancy` — checked against an official printed source and differs from the simulator definition (note fix needed or commit that resolved it).
- `n/a` — non-printed internal helper, surrogate, or historical codec marker (verify under its parent card/relic where applicable).

## Summary

| Category | Entries | Verified | Partial | Pending | Discrepancy | N/A |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Ironclad cards (base + upgrade faces) | 63 cards | 122 | 0 | 0 | 0 | 4 |
| Silent cards (base + upgrade faces) | 64 cards | 128 | 0 | 0 | 0 | 0 |
| Defect cards (base + upgrade faces) | 62 cards | 124 | 0 | 0 | 0 | 0 |
| Watcher cards (base + upgrade faces) | 64 cards | 128 | 0 | 0 | 0 | 0 |
| Colorless, curses, statuses & internal cards | 46 cards | 58 | 0 | 0 | 0 | 34 |
| Relics | 89 relics | 85 | 0 | 0 | 0 | 4 |
| Potions | 21 potions | 21 | 0 | 0 | 0 | 0 |
| Monsters | 140 monsters | 137 | 0 | 0 | 0 | 3 |
| Encounters | 64 encounters | 64 | 0 | 0 | 0 | 0 |
| Events | 41 events | 41 | 0 | 0 | 0 | 0 |
| Neow blessings | 20 blessings | 20 | 0 | 0 | 0 | 0 |
| Player-card & item runtime effects (`Powers` registry) | 66 effects | 66 | 0 | 0 | 0 | 0 |
| Enemy abilities & combat markers (`Powers` registry) | 31 abilities | 31 | 0 | 0 | 0 | 0 |

## Map & physical component setup

- **Acts I–III map boards:** All four printed faces (two Act I layouts on one
  double-sided board; Acts II and III on the second board) were verified against
  [retail board photographs](https://www.meeplemountain.com/reviews/slay-the-spire-the-board-game/)
  and are bundled in `sim/data/board_game_catalog.json`. Each face has 8 dark
  and 7 light slots, starts at a row-0 Encounter, and ends with four Campfires
  into the Boss (rows 12 / 9 / 8).
- **Map token inventory:** 8 dark tokens (3 Encounters, 3 Elites, 2 Events) and
  7 light tokens (1 Encounter, 1 Event, 3 Campfires, 2 Merchants), corroborated
  by a [retail component count](https://boardgamegeek.com/image/8229378/slay-the-spire-the-board-game)
  and replacement sets ([face and back counts](https://3dgo.app/models/makerworld/1918423),
  [replacement face counts](https://www.customeeple.com/product/slay-the-spire-compatible-tokens-107tk/)).
  Every map token's placement and face are visible from Act setup.
- **Burning Elite (Act IV unlocked, v2.30 p. 22):** Uniformly replaces one dealt
  dark Encounter token until the Emerald Key is earned, and supplies two Burns
  from the shared Status supply before the opening hand.
- **Physical supplies:** 10 Dazes; 36 Status cards (face assigned on gain;
  `BGVoidCard` shares this supply for Awakened One Phase 2's `Void` passive on
  Slimed); 6 Lightning / 6 Frost / 3 Dark Orb cubes (early box counts); 29-copy
  potion deck (capacity 3, or 2 at Ascension 4+); 58 shared relics + 20 Boss
  relics (including Ectoplasm per v2.30 p. 4).

## Rulebook v2.30 & gameplay rulings

### Combat, resources & items (v2.30 pp. 8, 12–20, 24)

- **Resource caps:** Block 20, Energy 6, Strength 8 (player and enemy, p. 24),
  Weak/Vulnerable 3, Miracles 5, Gold 70.
- **Zero-hit Attacks:** Declared Attacks with zero hits still consume applicable
  Weak and Vulnerable tokens under the literal timing on p. 24.
- **Miracles:** `:use_miracle` remains legal at 6 Energy (the token is spent and
  Energy remains at 6).
- **Turn & timing order:** Opening-draw reactions and reshuffles resolve before
  the die is rolled. Wrath queues 1 blockable damage in the selectable end-turn
  ability window. Temporary Retain leaves Ethereal active. Dark Embrace's
  end-turn draw protection follows the p. 18 FAQ.
- **Orbs (pp. 12–13, 16, 18–19):** Defect starts with 3 empty slots (+1
  Lightning from Cracked Core in the first start-of-turn ability window);
  Prismatic Shard equips 2 empty slots if the owner has none. A full Orb board
  evokes a chosen Orb before checking the cube supply to place the new Orb
  (`sim/crates/spire_core/src/subsystems.rs`). Dark Evoke deals `3 + powers in
  play`, with Consume/Amplify adding to the base independently of the per-Power
  term (p. 18 FAQ).
- **Potions & cards:** Potions are not cards, so Cunning Potion remains legal
  under Conclusion's card-play lock. Below-cap Entropic Brew offers can be
  skipped (p. 8). Unplayable Statuses and Curses have no Energy cost (excluded
  from zero-cost checks on All for One, Scrape, Claw, and Steam Barrier; Recycle
  yields 0 Energy).
- **Relics & physical decks:** Returned, skipped, or discarded potions and
  relics go to the bottom of their physical supply deck (p. 8), including Old
  Coin redraws at Merchant/Courier. Mark of Pain sets max HP to 6 (equivalent to
  an HP cap in solo since no board-game card, relic, or event raises max HP).
  All Act II–III Elites print the Upgraded Card Reward icon, so Molten/Toxic Egg
  spend no charge on them (p. 8).
- **User-clarified interactions:** Partial/empty physical Status or Daze supply
  gains take available copies and continue without blocking play or other
  effects; Corpse Explosion uses one combat-wide physical attachment shared
  across copies and stays attached through Omniscience cleanup; Doppelganger
  copies use the copying player's current cost; Feed qualifies summoned enemies.

### Run, Keys & Events (v2.30 pp. 4, 8–10, 13, 19–22)

- **Boss visibility:** The active Act Boss is inspectable once assigned
  ([designer ruling](https://boardgamegeek.com/thread/3442775/boss-hidden)); the
  remaining Boss deck, future Acts, and the second A13 Boss remain private.
- **Keys & Act IV:** Sapphire Key replaces an Elite or Treasure relic reward
  (p. 22). The standard Heart map goes directly from the Act IV Merchant to the
  Corrupt Heart (user-confirmed), with Shield & Spear inserted at Ascension 11
  (p. 20).
- **Events:** The first Exordium Event room triggers the automatic redraw on
  Act I Hallway Encounter, Merchant Encounter, and Dead Adventurer, even on a
  later floor. Dead Adventurer's follow-on Elite fight shares the same room, so
  die-control relics spent during Search stay spent (p. 19). Events with rewards
  and penalties (e.g., Mind Bloom `[Awake]`, Augmenter, Ominous Forge, Upgrade
  Shrine, Transmogrifier, Cursed Tome, Neow Option 3) resolve rewards/upgrades/
  transforms before HP loss or Curse (so a newly gained Omamori blocks the Curse
  and upgrades resolve even on lethal HP loss).

## Open rulings

Unresolved ambiguities in official written rules or component counts where the
simulator currently follows a deterministic convention:

| Issue | Current simulator convention | Needed clarification |
| --- | --- | --- |
| Exhausting virtual card copies | Transient copies disappear without ordinary Exhaust cleanup (no Feel No Pain trigger). | Whether a virtual Exhaust copy produces an Exhaust event. |
| Competing Double/Triple multipliers | One grant applies per original; larger multiplier takes precedence (`Triple` before `Double`). | Precedence when the one-multiplier rule permits more than one candidate. |
| Corpse Explosion attached to a Boss | Marked-Boss defeat uses its nominal stored row. | Whether a marked Boss's death damages all rows or one selected row. |
| Copied Shiv damage modifiers | Recorded history base includes the original token-specific Accuracy/per-use bonus, then applies copying-player ordinary modifiers. | Whether to keep that boosted base or start from 1 damage with copying-player token modifiers. |
| Copied Shiv card identity | Copied surrogate follows the transient card-copy lifecycle and increments card counters. | Whether the copied token remains a non-card Attack for card-play counters. |
| Multiple active Buffers | Oldest active Buffer copy absorbs HP loss first. | Selection/priority when multiple Buffer copies can prevent the same HP loss. |
| Heatsinks self-trigger | Under v2.30 p. 12 a Power enters play after resolving, so Heatsinks does not self-trigger; activation uses pre-play Power snapshot. | Explicit written confirmation of self-trigger timing. |
| Dolly's Mirror copier chains | Targets any owned die ability in solo play. | Whether a die-ability copier can itself be copied. |
| Snecko Confusion vs. free-play grants | Explicit free-play grants take precedence over Confused cost. | Official interaction between Confused first-card cost and free-play grants. |
| Writhing Mass Reactive on multi-hit Attacks | Queues a die reroll per unblocked Attack hit. | Whether multi-hit Attacks trigger Reactive once per hit or once per Attack. |
| Bullet Time returned copies | Cards leaving and returning to hand lose the free-play grant. | Whether a returned copy retains Bullet Time's free-play grant that turn. |
| Clumsy / Decay end-turn Exhaust ordering | Fixed end-turn cleanup order without nested choice over Feel No Pain/Decay. | Exact ordering between end-turn Ethereal Exhaust reactions and Decay damage. |
| Madness / Swivel / autoplay & fallback conventions | Overlapping free-play grants and unused Mayhem/Combust/Battle Hymn end-turn auto-fallbacks follow legacy deterministic conventions; stacked Tools of the Trade resolves sequential draw-1/discard-1 pairs. | Official timing for overlapping free-play grants, optional end-turn skips, and stacked Tools of the Trade. |
| Byrd Flight & Nemesis Intangible vs. Block | Flight caps each hit before enemy Block; Nemesis Intangible prevents HP loss for its marked intent. | Written confirmation of interaction with enemy Block if distinct from the general damage sequence. |
| Vault discard ordering | Discarded non-Retain hand uses deterministic Energy-sorted order. | Order of simultaneous Vault discards when top-of-discard cards (Scrape, Claw, Steam Barrier) care. |
| Component counts (map backs & 55-cube Orb split) | 8 dark / 7 light map token face-by-back split; 6 Lightning / 6 Frost / 3 Dark Orb cubes. | Direct publisher confirmation of map face-by-back counts and later 55-cube Orb color totals. |

## Solo-mode & simulator scope

The simulator covers standard solo runs across all four characters and Ascension
`0..13`. Quick Start, Daily Climb, and Custom Runs are outside scope.
Multiplayer-only text—row swaps (`Dash`, `Leap`, `Swift Strike`), teammate
targeting (`to any player` / `all players` / `Fungi Beast` Spore Cloud /
`Foreign Influence` other-player copy), multiplayer-only event options
(`A Note for Yourself`, `Face Trader`), and run trading—is solo-scoped (card-
and event-level solo notes are recorded in the tables below).

## Audit log

Record each verification session here (newest first).

| Date | Scope | Source | Summary |
| --- | --- | --- | --- |
| 2026-12-05 | Remove non-printed `BGVulnerableWatchPlayer` quirk | physical retail Act II Shelled Parasite A7 & Fungi Beast A7 photos | Removed legacy `BGVulnerableWatchPlayer` from `ShelledParasite` and the Power registry so Shelled Parasite A7's Vulnerable follows standard left-to-right row resolution (doubling Fungi Beast's following attack). **Entire catalog audit complete: 0 pending, 0 discrepancies.** |
| 2026-12-05 | Boss corrections (`BGCorruptHeart`/`_a11`, `BGChamp_a10`, `BGSlimeBoss_a10`, Collector/Time Eater `:party`) | physical retail Boss & Act IV audit (`3c9f4983`) | Resolved all 3 Boss discrepancies (`Corrupt Heart` A0/A11 Move 3 `2×2×2`, `Champ A10` 45 HP/player Anger heal, `Slime Boss A10` 1 Strength on Large Slime split) and aligned `:party` targeting on Collector's curse and Time Eater's `3 Slimed`. All 137 printed Monsters are now verified with 0 discrepancies. |
| 2026-12-05 | Non-deck Relics housekeeping (10 remaining entries) | Rulebook v2.30 & player boards | Marked 3 historical non-printed markers (`BGDiscardedHallwayEvent`, `BGDiscardedMerchantEvent`, `BGDiscardedOld Coin`) as `n/a` and verified the 7 rulebook/character-board items (`BGCrackedCore`, `BGPrismaticShard`, `BGRing of the Snake`, `BoardGame:BGMiracles`, `BoardGame:BGShivs`, `BoardGame:BGTheDieRelic`, `BoardGame:BurningBlood`). Relics now at 85 verified, 4 `n/a`, 0 pending. |
| 2026-12-05 | All Bosses (A0 & A10), Act IV (Shield & Spear + Corrupt Heart A0/A11), and Status cards (26 physical cards + 3 status wordings) | physical retail deck photos & user card transcription | Completed physical audit of all 64/64 Encounters, 137/137 printed Monsters (plus 3 legacy/test variants marked `n/a`), 31/31 printed Enemy abilities, and all 4/4 Status cards (`BGVoidCard` confirmed as Awakened One Phase 2's Void passive on Slimed). Confirmed A10 Boss `2 Gold` reward (-1 Gold), base/A11 Heart `3`/`5` Beat of Death cube slots, and Slime Boss Split `"On death"` wording. Caught **3 high-severity Boss discrepancies**: `BGCorruptHeart` & `_a11` Move 3 is `2×2×2` (currently `2×2`); `BGChamp_a10` Anger heals `45 HP/player` (currently hardcoded `40`); `BGSlimeBoss_a10` + `BGAcidSlime_L_hard_*_a10` double-count A10 Large Slime Strength (`2` instead of `1`). Also noted minor solo-identical `:party` metadata on Collector's curse and Time Eater's `3 Slimed`. Handoff drafted. |
| 2026-12-05 | Act III Darkling correction | physical retail deck audit (`a785d6f7`) | Restored the 2 HP self-heal after the 3-damage hit on all three retail Darklings. Combat coverage verifies damage, self-targeting, and the 8 HP cap. The Monster audit has 108 verified entries and 0 discrepancies. |
| 2026-12-05 | Act III Regular/A7 Encounters, Elites (Base/A1/A12), and Summons (43 physical cards) | physical retail deck photos | Verified all 15 Act III non-Boss Encounters (12 Regular/A7, 3 Elites), 25 Monsters/Summons (closing Maw base 6 / A7 8 Slam, Spiker 5-slot Thorns cap, and Writhing Mass Reactive wording), and 9 enemy abilities (`BGIntangibleEnemy`, `BGOrbWalkerPower`, `BGReactivePower`, `BGRegrowPower`, `BGShiftingPower`, `BGSlowPower`, `BGSpiker`, `Explosive`, `Fading`). Caught **1 high-severity Monster discrepancy** across all 3 Darklings (`BGDarkling_2S3`, `32S`, `S32`): the `3 [Hit]` face prints `3 [Hit] Heals 2 HP.`, missing `heal(2)` in `CohortsAndThieves`. Handoff drafted. |
| 2026-12-05 | Act II Monster corrections | physical retail deck audit (`a8815fe6`) | Resolved all three discrepancies and restored party targeting for the single-hit move on all three Book of Stabbing variants. Combat tests cover Taskmaster A1 HP and loop, Taskmaster A12 move order, Blue Slaver summon damage on faces 3 and 4, and Book of Stabbing targeting. The Monster audit has 80 verified entries and 0 discrepancies. |
| 2026-12-05 | Act II Regular/A7 Encounters, Elites (Base/A1/A12), and Summons (57 physical cards) | physical retail deck photos | Verified all 17 Act II non-Boss Encounters (14 Regular/A7, 3 Elites), 31 Monsters/Summons (closing Bronze Orb `2 [Hit] [Daze]` / `3 [Block] to Automaton` and Snecko wording; confirmed Shelled Parasite A7 has no printed Vulnerable-watcher text), and 3 enemy abilities (`BGConfusion`, `BGFlight`, `BGPainful Stabs`). Caught **3 high-severity Monster discrepancies** (`BGSlaverBoss_a1`: 15 HP + `[Party] 2 [Hit] [1 Daze] [Strength]`; `BGSlaverBoss_a12`: missing `1 [Hit]`; `BGBlueSlaver_W2d`: `[3][4]` is `3 [Hit]`, not `2 [Hit]`) plus 1 minor multiplayer metadata note (`BGBookOfStabbing*` single-hit move missing `:party`). |
| 2026-12-05 | Act I Monster corrections | physical retail deck audit (`0b265fdc`) | Resolved all four discrepancies. Combat tests cover Blue Slaver damage and Daze, Fungi Beast and Mad Gremlin variant HP, and Red Slaver's delayed attack and hit-before-Daze order. The Monster audit has 46 verified entries and 0 discrepancies. |
| 2026-12-05 | Act I Entry Encounters, Regular/A7 Encounters, Elites (Base/A1/A12), and Summons (66 physical cards) | physical retail deck photos | Verified all 21 Act I non-Boss Encounters (4 Entry, 14 Regular/A7, 3 Elites), 42 Monsters/Summons (including all 9 Elite faces and base Large Slime split summons), and 6 enemy abilities (`Angry`, `BGAnger`, `BGCurl Up`, `BGSpore Cloud`, `BGThieveryPower`, `Ritual`). Caught **4 Monster discrepancies**: `BGBlueSlaver_W3D` (`[5][6]` is `2 [Hit] [Daze]`, not 3), `BGFungiBeast_21S` (6 HP, not 5), `BGGremlinAngry` summon (5 HP, not 4), and `BGRedSlaver` (`[3][4]` missing `acts_last: true`; `[1][2]` hit before Daze). Handoff drafted. |
| 2026-12-03 | Act II–III Event corrections | physical retail deck audit (`a06b08df`) | Resolved all four discrepancies. Tests cover Woman in Blue's 1/2 Gold prices and purchase eligibility, Mind Bloom's `[War]` Relic and normal Card Reward, the order of all three Cursed Tome options, and Augmenter's upgrade and transforms before HP loss. All 41 Events are verified. |
| 2026-12-03 | Act II & III Events (33 physical cards / 24 remaining unique keys) | physical retail deck photos | Completed physical audit of all 41 Events across Acts I–III. Verified Act II (14 base + 5 A3) and Act III (11 base + 2 A3 including confirmed single `Encounter!` + 1 Colorless unlock `Sensory Stone`) pool membership and copy counts. 20 events verified cleanly (closing all remaining Event open rulings: `Colosseum`, `Forgotten Altar`, `The Moai Head`, Act III A3 Hallway count, and `BGSecretPortalRelic` as Event helper). Caught **4 discrepancies**: `BGThe Woman in Blue` (1/2 Gold vs 2/3 Gold), `BGMindBloom` (`[War]` missing normal Card Reward), `BGCursed Tome` (all 3 options resolve penalty before reward), and `BGDrug Dealer` / Augmenter (loses HP before upgrade/transform). Handoff drafted. |
| 2026-12-03 | Act I Event corrections | physical retail deck audit (`b10f1381`) | Resolved all six discrepancies. Replay and unit coverage checks both Wheel outcome paths and die adjustments, Dead Adventurer's first `?` redraw and drawn Elite rewards, Ancient Temple's direct HP loss, and the printed effect order for Transmogrifier, Ominous Forge, and Upgrade Shrine. |
| 2026-12-03 | Act I Events (18 physical cards / 17 unique keys: 12 base + 6 A3) | physical retail deck photos | Verified Act I pool membership and A3 badges (18/18 match, including 2× `Encounter!` and 1× `The Merchant`). Eleven event definitions matched the printed cards. The six discrepancies involved the Wheel's die faces, Dead Adventurer's first `?` and Elite rewards, Ancient Temple's HP loss, and effect order on Transmogrifier, Ominous Forge, and Upgrade Shrine. |
| 2026-12-03 | Neow blessings (20 cards) | physical retail deck photo | All 20 blue-option triplets and all 6 colorless-unlock padlocks match `Spire.Neow`. The fix grants the printed 3 Gold before the opening card reward and restores the printed Option 3 effect order. Resolve the fix commit SHA with `git rev-parse ':/^Fix Neow blessing opener and effect order'`. |
| 2026-12-03 | Runtime effects & enemy abilities (`Powers` registry, 98 entries) | verified parent cards/items (compendium card images + rulebook v2.30) | Split `Powers` registry audit into 66 player-card/item runtime effects (all flipped to `verified` via their verified parent cards/relics/potions) and 32 enemy abilities/markers (still `pending`, annotated with parent enemies for the upcoming Monster audit). |
| 2026-12-03 | Final relic fixes (`BGAkabeko`, `BGRed Skull`, `BGCalipers`) | compendium card images | Resolved all 3 remaining relic discrepancies with backward-compatible v1 codec support (`0fc578a6`, `064e3987`, Calipers commit). 0 discrepancies remain across all 382 audited compendium items (655 faces). |
| 2026-12-03 | Discrepancy fixes (cards & relics) | compendium card images | Fixed `BGClaw+`, `BGMeteorStrike+`, `BGSadistic Nature`/`+`, `BGDouble Tap+` (`fb257007`), `BGLegSweep`, `BGPerseverance` (`5de5db37`), `BGMayhemPower` (`30519fbb`), and `BGRed Skull` price, `BGNinjaScroll` payment, `BGRing of the Serpent` trigger (`9632156e`). Only 3 minor v1-checkpoint-preserving relic differences remain (`BGAkabeko`, `BGCalipers`, `BGRed Skull` trigger). |
| 2026-12-03 | Silent (64), Defect (62), Watcher (64), Colorless (22), Curses (10), Potions (21), Relics (78) | compendium card images (`rustywolf.github.io/sts/`) | Staged visual workflow audit (321 items / 533 faces): 5 high-severity discrepancies (`BGClaw+`, `BGMeteorStrike+`, `BGSadistic Nature`, `BGMayhem`, `BGRed Skull`), 8 minor discrepancies (`BGLegSweep`, `BGTURBO`, `BGPerseverance`, `BGAkabeko`, `BGCalipers`, `BGNinjaScroll`, `BGRed Skull` trigger, `BGRing of the Serpent`), and 13 solo-mode notes. All 10 Curses and 21 Potions matched cleanly. |
| 2026-12-02 | Ironclad cards (61 cards / 122 faces) | compendium card images (`rustywolf.github.io/sts/`) | Visual workflow audit: 121 faces verified, 1 minor discrepancy (`BGDouble Tap+` omits non-replayable restriction), `BGUppercut+` resolved (2 Vuln, 1 Weak), 3 solo-mode `to any player` notes (`BGDefend_R+`, `BGSpot Weakness`, `BGTrue Grit`). |
| 2026-12-02 | Initial baseline | Registered Elixir catalog + `docs/catalog.md` | Seeded complete catalog inventory (299 base / 277 upgrade cards, 89 relics, 21 potions, 140 monsters, 64 encounters, 41 events, 20 Neow blessings, 98 powers), carrying over existing rulebook v2.30 inspections (`Heavy Blade`, `Twin Strike`, `Dark Embrace` FAQ) and open-ruling flags. |

---

## Ironclad cards (63)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAnger` | verified | verified | compendium card images |  |
| `BGBarricade` | verified | verified | compendium card images |  |
| `BGBash` | verified | verified | compendium card images |  |
| `BGBattle Trance` | verified | verified | compendium card images |  |
| `BGBerserk` | verified | verified | compendium card images |  |
| `BGBlood for Blood` | verified | verified | compendium card images |  |
| `BGBludgeon` | verified | verified | compendium card images |  |
| `BGBody Slam` | verified | verified | compendium card images |  |
| `BGBurning Pact` | verified | verified | compendium card images |  |
| `BGCarnage` | verified | verified | compendium card images |  |
| `BGClash` | verified | verified | compendium card images |  |
| `BGCleave` | verified | verified | compendium card images |  |
| `BGClothesline` | verified | verified | compendium card images |  |
| `BGCombust` | verified | verified | compendium card images |  |
| `BGCorruption` | verified | verified | compendium card images |  |
| `BGDark Embrace` | verified | verified | compendium card images |  |
| `BGDefend_R` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGDemon Form` | verified | verified | compendium card images |  |
| `BGDisarm` | verified | verified | compendium card images |  |
| `BGDouble Tap` | verified | verified | compendium card images | Fixed `BGDouble Tap+` `replayable: true` (`fb257007`) |
| `BGEntrench` | verified | verified | compendium card images |  |
| `BGEvolve` | verified | verified | compendium card images |  |
| `BGExhume` | verified | verified | compendium card images |  |
| `BGFeed` | verified | verified | compendium card images |  |
| `BGFeel No Pain` | verified | verified | compendium card images |  |
| `BGFiend Fire` | verified | verified | compendium card images |  |
| `BGFire Breathing` | verified | verified | compendium card images |  |
| `BGFlame Barrier` | verified | verified | compendium card images |  |
| `BGFlex` | verified | verified | compendium card images |  |
| `BGGhostly Armor` | verified | verified | compendium card images |  |
| `BGHavoc` | verified | verified | compendium card images |  |
| `BGHeadbutt` | verified | verified | compendium card images |  |
| `BGHeavy Blade` | verified | verified | rulebook v2.30 p.7 + compendium card images | Base and upgrade verified |
| `BGImmolate` | verified | verified | compendium card images |  |
| `BGImpervious` | verified | verified | compendium card images |  |
| `BGInflame` | verified | verified | compendium card images |  |
| `BGIron Wave` | verified | verified | compendium card images |  |
| `BGIronWaveShield` | n/a | n/a | — | Internal choice option; verify under `BGIron Wave` / Shield & Spear |
| `BGIronWaveSpear` | n/a | n/a | — | Internal choice option; verify under `BGIron Wave` / Shield & Spear |
| `BGJuggernaut` | verified | verified | compendium card images |  |
| `BGLimit Break` | verified | verified | compendium card images |  |
| `BGMetallicize` | verified | verified | compendium card images |  |
| `BGOffering` | verified | verified | compendium card images |  |
| `BGPerfected Strike` | verified | verified | compendium card images |  |
| `BGPommel Strike` | verified | verified | compendium card images |  |
| `BGPower Through` | verified | verified | compendium card images |  |
| `BGRage` | verified | verified | compendium card images |  |
| `BGRampage` | verified | verified | compendium card images |  |
| `BGRupture` | verified | verified | compendium card images |  |
| `BGSecond Wind` | verified | verified | compendium card images |  |
| `BGSeeing Red` | verified | verified | compendium card images |  |
| `BGSentinel` | verified | verified | compendium card images |  |
| `BGSever Soul` | verified | verified | compendium card images |  |
| `BGShockwave` | verified | verified | compendium card images |  |
| `BGShrug It Off` | verified | verified | compendium card images |  |
| `BGSpot Weakness` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGStrike_R` | verified | verified | compendium card images |  |
| `BGTrue Grit` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGTwin Strike` | verified | verified | rulebook v2.30 p.14 + compendium card images | Base and upgrade verified |
| `BGUppercut` | verified | verified | compendium card images | Upgrade confirmed: 2 Energy, 3 Hit, 2 Vulnerable, 1 Weak |
| `BGWarcry` | verified | verified | compendium card images |  |
| `BGWhirlwind` | verified | verified | compendium card images |  |
| `BGWild Strike` | verified | verified | compendium card images |  |

## Silent cards (64)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAThousandCuts` | verified | verified | compendium card images | |
| `BGAccuracy` | verified | verified | compendium card images | |
| `BGAcrobatics` | verified | verified | compendium card images | |
| `BGAdrenaline` | verified | verified | compendium card images | |
| `BGAfterImage` | verified | verified | compendium card images | |
| `BGAllOutAttack` | verified | verified | compendium card images | |
| `BGBackflip` | verified | verified | compendium card images | |
| `BGBackstab` | verified | verified | compendium card images | |
| `BGBane` | verified | verified | compendium card images | |
| `BGBladeDance` | verified | verified | compendium card images | |
| `BGBlur` | verified | verified | compendium card images | |
| `BGBouncingFlask` | verified | verified | compendium card images | |
| `BGBulletTime` | verified | verified | compendium card images | |
| `BGBurst` | verified | verified | compendium card images | |
| `BGCalculatedGamble` | verified | verified | compendium card images | |
| `BGCatalyst` | verified | verified | compendium card images | |
| `BGChoke` | verified | verified | compendium card images | |
| `BGCloakAndDagger` | verified | verified | compendium card images | |
| `BGConcentrate` | verified | verified | compendium card images | |
| `BGCorpseExplosion` | verified | verified | compendium card images | |
| `BGCripplingCloud` | verified | verified | compendium card images | |
| `BGDaggerSpray` | verified | verified | compendium card images | |
| `BGDaggerThrow` | verified | verified | compendium card images | |
| `BGDash` | verified | verified | compendium card images | Solo note: effect — 2 damage/block (base), 3 damage/block (upg), plus 'You may switch rows with another player.' on both faces. |
| `BGDeadlyPoison` | verified | verified | compendium card images | |
| `BGDefend_G` | verified | verified | compendium card images | Solo note: targeting — Defend+ says '2 [Block] to any player.' |
| `BGDeflect` | verified | verified | compendium card images | |
| `BGDieDieDie` | verified | verified | compendium card images | |
| `BGDistraction` | verified | verified | compendium card images | |
| `BGDodgeAndRoll` | verified | verified | compendium card images | Solo note: targeting — Dodge and Roll says '1 [Block] 1 [Block] Each [Block] can go to any player.' (and Dodge and Roll+ says '1 [Block] 1 [Block] 1 [Block] Each [Block] can go to any player.') |
| `BGDoppelganger` | verified | verified | compendium card images | |
| `BGEnvenom` | verified | verified | compendium card images | |
| `BGEscapePlan` | verified | verified | compendium card images | |
| `BGExpertise` | verified | verified | compendium card images | |
| `BGFinisher` | verified | verified | compendium card images | |
| `BGFlechettes` | verified | verified | compendium card images | |
| `BGFootwork` | verified | verified | compendium card images | |
| `BGGrandFinale` | verified | verified | compendium card images | |
| `BGInfinite Blades` | verified | verified | compendium card images | |
| `BGLegSweep` | verified | verified | compendium card images | Fixed effect order: Weak before Block (`5de5db37`) |
| `BGMalaise` | verified | verified | compendium card images | |
| `BGMasterful Stab` | verified | verified | compendium card images | |
| `BGNeutralize` | verified | verified | compendium card images | |
| `BGNoxiousFumes` | verified | verified | compendium card images | |
| `BGOutmaneuver` | verified | verified | compendium card images | |
| `BGPiercingWail` | verified | verified | compendium card images | |
| `BGPoisonedStab` | verified | verified | compendium card images | |
| `BGPredator` | verified | verified | compendium card images | Solo note: targeting — Both base and upgraded images state "Any player draws 2 cards." |
| `BGPrepared` | verified | verified | compendium card images | |
| `BGReflex` | verified | verified | compendium card images | |
| `BGRiddleWithHoles` | verified | verified | compendium card images | |
| `BGSetup` | verified | verified | compendium card images | Solo note: targeting — [1 green energy] / [2 green energy] to any player. Exhaust. |
| `BGSkewer` | verified | verified | compendium card images | |
| `BGSlice` | verified | verified | compendium card images | |
| `BGSneakyStrike` | verified | verified | compendium card images | |
| `BGStormOfSteel` | verified | verified | compendium card images | |
| `BGStrike_G` | verified | verified | compendium card images | |
| `BGSurvivor` | verified | verified | compendium card images | |
| `BGTactician` | verified | verified | compendium card images | |
| `BGTerror` | verified | verified | compendium card images | |
| `BGToolsOfTheTrade` | verified | verified | compendium card images | |
| `BGUnload` | verified | verified | compendium card images | |
| `BGWellLaidPlans` | verified | verified | compendium card images | |
| `BGWraithForm` | verified | verified | compendium card images | |

## Defect cards (62)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAllForOne` | verified | verified | compendium card images | |
| `BGAmplify` | verified | verified | compendium card images | |
| `BGBallLightning` | verified | verified | compendium card images | |
| `BGBarrage` | verified | verified | compendium card images | |
| `BGBeamCell` | verified | verified | compendium card images | |
| `BGBlizzard` | verified | verified | compendium card images | |
| `BGBuffer` | verified | verified | compendium card images | |
| `BGCapacitor` | verified | verified | compendium card images | |
| `BGChaos` | verified | verified | compendium card images | |
| `BGChargeBattery` | verified | verified | compendium card images | |
| `BGClaw` | verified | verified | compendium card images | Fixed `BGClaw+` conditional damage 3 -> 4 (`fb257007`) |
| `BGClaw2` | verified | verified | compendium card images | |
| `BGColdSnap` | verified | verified | compendium card images | |
| `BGCompileDriver` | verified | verified | compendium card images | |
| `BGConsume` | verified | verified | compendium card images | |
| `BGCoolheaded` | verified | verified | compendium card images | |
| `BGCoreSurge` | verified | verified | compendium card images | |
| `BGDarkness` | verified | verified | compendium card images | |
| `BGDefend_B` | verified | verified | compendium card images | |
| `BGDefragment` | verified | verified | compendium card images | |
| `BGDoomAndGloom` | verified | verified | compendium card images | |
| `BGDoubleEnergy` | verified | verified | compendium card images | |
| `BGDualcast` | verified | verified | compendium card images | |
| `BGEchoForm` | verified | verified | compendium card images | |
| `BGElectrodynamics` | verified | verified | compendium card images | |
| `BGEquilibrium` | verified | verified | compendium card images | |
| `BGFTL` | verified | verified | compendium card images | |
| `BGFission` | verified | verified | compendium card images | |
| `BGForceField` | verified | verified | compendium card images | |
| `BGFusion` | verified | verified | compendium card images | |
| `BGGlacier` | verified | verified | compendium card images | |
| `BGGoForTheEyes` | verified | verified | compendium card images | |
| `BGHeatsinks` | verified | verified | compendium card images | |
| `BGHologram` | verified | verified | compendium card images | |
| `BGHyperbeam` | verified | verified | compendium card images | |
| `BGLeap` | verified | verified | compendium card images | Solo note: effect — 2/3 Block to any player. You may switch rows with another player. |
| `BGLoop` | verified | verified | compendium card images | |
| `BGMachineLearning` | verified | verified | compendium card images | |
| `BGMelter` | verified | verified | compendium card images | |
| `BGMeteorStrike` | verified | verified | compendium card images | Fixed `BGMeteorStrike+` damage 15 -> 12 (`fb257007`) |
| `BGMultiCast` | verified | verified | compendium card images | |
| `BGOverclock` | verified | verified | compendium card images | |
| `BGRainbow` | verified | verified | compendium card images | |
| `BGRecursion` | verified | verified | compendium card images | |
| `BGRecycle` | verified | verified | compendium card images | |
| `BGReinforcedBody` | verified | verified | compendium card images | |
| `BGReprogram` | verified | verified | compendium card images | |
| `BGScrape` | verified | verified | compendium card images | |
| `BGSeek` | verified | verified | compendium card images | |
| `BGSkim` | verified | verified | compendium card images | |
| `BGStack` | verified | verified | compendium card images | |
| `BGStaticDischarge` | verified | verified | compendium card images | |
| `BGSteamBarrier` | verified | verified | compendium card images | |
| `BGStorm` | verified | verified | compendium card images | |
| `BGStreamline` | verified | verified | compendium card images | |
| `BGStrike_B` | verified | verified | compendium card images | |
| `BGSunder` | verified | verified | compendium card images | |
| `BGSweepingBeam` | verified | verified | compendium card images | |
| `BGTURBO` | verified | verified | compendium card images | Normal-deck grey banner; `:uncommon` metadata matches other Defect normal-deck cards |
| `BGTempest` | verified | verified | compendium card images | |
| `BGThunderStrike` | verified | verified | compendium card images | |
| `BGZap` | verified | verified | compendium card images | |

## Watcher cards (64)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGBattleHymn` | verified | verified | compendium card images | |
| `BGBlasphemy` | verified | verified | compendium card images | |
| `BGBrilliance` | verified | verified | compendium card images | |
| `BGCarveReality` | verified | verified | compendium card images | |
| `BGCollect` | verified | verified | compendium card images | |
| `BGConclude` | verified | verified | compendium card images | |
| `BGConjureBlade` | verified | verified | compendium card images | |
| `BGConsecrate` | verified | verified | compendium card images | |
| `BGCrescendo` | verified | verified | compendium card images | |
| `BGCrushJoints` | verified | verified | compendium card images | |
| `BGCutThroughFate` | verified | verified | compendium card images | |
| `BGDefend_W` | verified | verified | compendium card images | Solo note: targeting — Defend+ (upgrade): '2 Block to any player.' |
| `BGDeusExMachina` | verified | verified | compendium card images | |
| `BGDevaForm` | verified | verified | compendium card images | |
| `BGDevotion` | verified | verified | compendium card images | |
| `BGEmptyBody` | verified | verified | compendium card images | |
| `BGEmptyFist` | verified | verified | compendium card images | |
| `BGEmptyMind` | verified | verified | compendium card images | |
| `BGEruption` | verified | verified | compendium card images | |
| `BGEstablishment` | verified | verified | compendium card images | |
| `BGFearNoEvil` | verified | verified | compendium card images | |
| `BGFlurryOfBlows` | verified | verified | compendium card images | |
| `BGFlyingSleeves` | verified | verified | compendium card images | |
| `BGForeignInfluence` | verified | verified | compendium card images | Solo note: effect — Cost 2 Attack: '3 damage (4 on +) - or - Play a copy of the last Attack played by another player this turn.' |
| `BGForesight` | verified | verified | compendium card images | |
| `BGHalt` | verified | verified | compendium card images | |
| `BGIndignation` | verified | verified | compendium card images | |
| `BGInnerPeace` | verified | verified | compendium card images | |
| `BGJudgment` | verified | verified | compendium card images | |
| `BGJustLucky` | verified | verified | compendium card images | |
| `BGLikeWater` | verified | verified | compendium card images | |
| `BGMeditate` | verified | verified | compendium card images | |
| `BGMentalFortress` | verified | verified | compendium card images | |
| `BGNirvana` | verified | verified | compendium card images | |
| `BGOmega` | verified | verified | compendium card images | |
| `BGOmniscience` | verified | verified | compendium card images | |
| `BGPerseverance` | verified | verified | compendium card images | Fixed single combined Block grant when retained (`5de5db37`) |
| `BGPray` | verified | verified | compendium card images | |
| `BGProstrate` | verified | verified | compendium card images | |
| `BGProtect` | verified | verified | compendium card images | |
| `BGRagnarok` | verified | verified | compendium card images | |
| `BGReachHeaven` | verified | verified | compendium card images | |
| `BGRushdown` | verified | verified | compendium card images | |
| `BGSandsOfTime` | verified | verified | compendium card images | |
| `BGSashWhip` | verified | verified | compendium card images | |
| `BGScrawl` | verified | verified | compendium card images | |
| `BGSignatureMove` | verified | verified | compendium card images | |
| `BGSimmeringFury` | verified | verified | compendium card images | |
| `BGSpiritShield` | verified | verified | compendium card images | |
| `BGStrike_W` | verified | verified | compendium card images | |
| `BGStudy` | verified | verified | compendium card images | |
| `BGSwivel` | verified | verified | compendium card images | |
| `BGTalkToTheHand` | verified | verified | compendium card images | |
| `BGTantrum` | verified | verified | compendium card images | |
| `BGThirdEye` | verified | verified | compendium card images | |
| `BGTranquility` | verified | verified | compendium card images | |
| `BGVault` | verified | verified | compendium card images | |
| `BGVigilance` | verified | verified | compendium card images | |
| `BGWallop` | verified | verified | compendium card images | |
| `BGWeave` | verified | verified | compendium card images | |
| `BGWindmillStrike` | verified | verified | compendium card images | |
| `BGWish` | verified | verified | compendium card images | |
| `BGWorship` | verified | verified | compendium card images | |
| `BGWreathOfFlame` | verified | verified | compendium card images | |

## Colorless, curses, statuses & internal cards (46)

| Key | Kind | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- | --- |
| `BGBurn` | status | verified | n/a | physical retail card transcription | `Put in your discard pile. Unplayable. End of turn: Take 1 damage if this is in your hand` |
| `BGDazed` | status | verified | n/a | physical retail card transcription | `Put on top of your draw pile. Unplayable. Ethereal.` |
| `BGSlimed` | status | verified | n/a | physical retail card transcription | `Put in your discard pile. Play 1 energy to Exhaust` |
| `BGVoidCard` | status | verified | n/a | physical retail Awakened One Phase 2 photo | Runtime representation of Awakened One Phase 2's `Void` passive on Slimed (`Whenever you draw a [Slimed], you must immediately pay 1 Energy to Exhaust it, if able.`) |
| `BGAscendersBane` | curse | verified | n/a | compendium card images | |
| `BGClumsy` | curse | verified | n/a | compendium card images | |
| `BGDecay` | curse | verified | n/a | compendium card images | |
| `BGDoubt` | curse | verified | n/a | compendium card images | |
| `BGInjury` | curse | verified | n/a | compendium card images | |
| `BGPain` | curse | verified | n/a | compendium card images | |
| `BGParasite` | curse | verified | n/a | compendium card images | |
| `BGRegret` | curse | verified | n/a | compendium card images | |
| `BGShame` | curse | verified | n/a | compendium card images | |
| `BGWrithe` | curse | verified | n/a | compendium card images | |
| `BGHandOfGreed` | attack | verified | verified | compendium card images | |
| `BGApotheosis` | power | verified | verified | compendium card images | |
| `BGMayhem` | power | verified | verified | compendium card images | Fixed `BGMayhemPower` to `:turn_start` trigger (`30519fbb`) |
| `BGThe Bomb` | power | verified | verified | compendium card images | |
| `BGMaster of Strategy` | skill | verified | verified | compendium card images | |
| `BGDramatic Entrance` | attack | verified | verified | compendium card images | |
| `BGFlash of Steel` | attack | verified | verified | compendium card images | |
| `BGMind Blast` | attack | verified | verified | compendium card images | |
| `BGSwift Strike` | attack | verified | verified | compendium card images | Solo note: row_switch_effect — Includes 'You may switch rows with another player.' on both Swift Strike and Swift Strike+. |
| `BGPanache` | power | verified | verified | compendium card images | |
| `BGSadistic Nature` | power | verified | verified | compendium card images | Fixed cost 1 -> 0 on base and upgrade (`fb257007`) |
| `BGBlind` | skill | verified | verified | compendium card images | |
| `BGDarkShackles` | skill | verified | verified | compendium card images | |
| `BGFinesse` | skill | verified | verified | compendium card images | |
| `BGGhostly` | skill | verified | verified | compendium card images | |
| `BGGood Instincts` | skill | verified | verified | compendium card images | Solo note: targeting — Card text says "1 [Block] to any player." (base) and "2 [Block] to any player." (upgraded). |
| `BGImpatience` | skill | verified | verified | compendium card images | |
| `BGMadness` | skill | verified | verified | compendium card images | |
| `BGPanacea` | skill | verified | verified | compendium card images | Solo note: target — Base: 'Remove all [Weak] [Vulnerable] from any player.' Upgrade: 'Remove all [Weak] [Vulnerable] from all players.' |
| `BGPurity` | skill | verified | verified | compendium card images | |
| `BGThinking Ahead` | skill | verified | verified | compendium card images | |
| `BGTrip` | skill | verified | verified | compendium card images | |
| `BGShivSurrogate` | attack | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGBecomeAlmighty` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGDuality2Block` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGDuality2Damage` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGFameAndFortune` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGGremlinHornDrawACard` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGGremlinHornGainEnergy` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGLiveForever` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGSneckoEyeDrawTwoCards` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGSneckoEyeGainDazed` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |

## Relics (89)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAkabeko` | verified | compendium card images | Fixed to temporary `+1 :strength` expiring on `:attack_played` (`0fc578a6`) |
| `BGAnchor` | verified | compendium card images | |
| `BGAstrolabe` | verified | compendium card images | |
| `BGBag of Preparation` | verified | compendium card images | |
| `BGBird Faced Urn` | verified | compendium card images | |
| `BGBlack Blood` | verified | compendium card images | |
| `BGBlood Vial` | verified | compendium card images | |
| `BGBlue Candle` | verified | compendium card images | |
| `BGCalipers` | verified | compendium card images | Fixed to reactive leftover Block restoration via `TurnStats.leftover_block` |
| `BGCalling Bell` | verified | compendium card images | |
| `BGCaptainsWheel` | verified | compendium card images | |
| `BGCentennialPuzzle` | verified | compendium card images | |
| `BGCharonsAshes` | verified | compendium card images | |
| `BGCoffee Dripper` | verified | compendium card images | |
| `BGCrackedCore` | verified | rulebook v2.30 p.16 + Defect player board | Start of combat: Channel 1 Lightning |
| `BGCursed Key` | verified | compendium card images | |
| `BGDead Branch` | verified | compendium card images | |
| `BGDiscardedHallwayEvent` | n/a | frozen Python inventory | Historical non-printed display marker; absent from playable supplies |
| `BGDiscardedMerchantEvent` | n/a | frozen Python inventory | Historical non-printed display marker; absent from playable supplies |
| `BGDiscardedOld Coin` | n/a | frozen Python inventory | Historical non-printed Merchant discard marker; physical rule redraws |
| `BGDollysMirror` | verified | compendium card images | Solo note: targeting — Die [1]: "Trigger a die relic ability. Its owner gains the effect." (can target any player's die relic in multiplayer, with its owner gaining the effect) |
| `BGDu-Vu Doll` | verified | compendium card images | |
| `BGDuality` | verified | compendium card images | |
| `BGEctoplasm` | verified | compendium card images | |
| `BGEmpty Cage` | verified | compendium card images | |
| `BGEnchiridion` | verified | compendium card images | |
| `BGFrozenCore` | verified | compendium card images | |
| `BGFusion Hammer` | verified | compendium card images | |
| `BGGambling Chip` | verified | compendium card images | |
| `BGGolden Idol` | verified | compendium card images | |
| `BGGoldenEye` | verified | compendium card images | |
| `BGGremlin Horn` | verified | compendium card images | |
| `BGHappy Flower` | verified | compendium card images | |
| `BGHolyWater` | verified | compendium card images | |
| `BGHornCleat` | verified | compendium card images | |
| `BGIce Cream` | verified | compendium card images | |
| `BGIncense Burner` | verified | compendium card images | |
| `BGInkBottle` | verified | compendium card images | |
| `BGLantern` | verified | compendium card images | |
| `BGMarkOfPain` | verified | compendium card images | |
| `BGMeat on the Bone` | verified | compendium card images | |
| `BGMercury Hourglass` | verified | compendium card images | |
| `BGMolten Egg 2` | verified | compendium card images | |
| `BGMummified Hand` | verified | compendium card images | |
| `BGMutagenicStrength` | verified | compendium card images | |
| `BGNecronomicon` | verified | compendium card images | |
| `BGNilry's Codex` | verified | compendium card images | Solo note: targeting / solo-mode scope — [4] Trigger a [2] ability. Its owner gains the effect. |
| `BGNinjaScroll` | verified | compendium card images | Fixed `@merchant_terms` `payment: true` (`9632156e`) |
| `BGOddly Smooth Stone` | verified | compendium card images | |
| `BGOld Coin` | verified | compendium card images | |
| `BGOmamori` | verified | compendium card images | |
| `BGOrichalcum` | verified | compendium card images | |
| `BGOrrery` | verified | compendium card images | |
| `BGPandora's Box` | verified | compendium card images | |
| `BGPeace Pipe` | verified | compendium card images | |
| `BGPen Nib` | verified | compendium card images | |
| `BGPocketwatch` | verified | compendium card images | |
| `BGPrismaticShard` | verified | rulebook v2.30 p.19 | Equips 2-slot Orb board when owner has none |
| `BGRed Skull` | verified | compendium card images | Fixed price 8 -> 9 Gold (`9632156e`) and activatable once-per-combat after shuffle (`064e3987`) |
| `BGRedMask` | verified | compendium card images | |
| `BGRegal Pillow` | verified | compendium card images | |
| `BGRing of the Serpent` | verified | compendium card images | Fixed to `:turn_start` draw trigger (`9632156e`) |
| `BGRing of the Snake` | verified | rulebook v2.30 pp.3, 5 + Silent player board | Turn 1: Draw 2 cards |
| `BGRunic Pyramid` | verified | compendium card images | |
| `BGSecretPortalRelic` | n/a | physical retail Act III event photo | Event-granted virtual helper for `BGSecretPortal` (`Secret Portal`), not a printed relic card |
| `BGSelf Forming Clay` | verified | compendium card images | |
| `BGSnecko Eye` | verified | compendium card images | |
| `BGSozu` | verified | compendium card images | |
| `BGSsserpentHead` | verified | compendium card images | |
| `BGStoneCalendar` | verified | compendium card images | |
| `BGStrikeDummy` | verified | compendium card images | |
| `BGSundial` | verified | compendium card images | |
| `BGTheAbacus` | verified | compendium card images | |
| `BGTheBoot` | verified | compendium card images | |
| `BGTheCourier` | verified | compendium card images | |
| `BGTiny House` | verified | compendium card images | |
| `BGToolbox` | verified | compendium card images | |
| `BGToxic Egg 2` | verified | compendium card images | |
| `BGTungstenRod` | verified | compendium card images | |
| `BGVajra` | verified | compendium card images | |
| `BGWar Paint` | verified | compendium card images | |
| `BGWhetstone` | verified | compendium card images | |
| `BGWhite Beast Statue` | verified | compendium card images | |
| `BGWingedGreaves` | verified | compendium card images | |
| `BGWristBlade` | verified | compendium card images | |
| `BoardGame:BGMiracles` | verified | rulebook v2.30 pp.16–17 + Watcher player board | Watcher Miracle board; starts combat with 1 Miracle |
| `BoardGame:BGShivs` | verified | rulebook v2.30 pp.16–17 + Silent player board | Silent Shiv board reference |
| `BoardGame:BGTheDieRelic` | verified | rulebook v2.30 pp.5, 7 | Solo Loaded Die (4–5: 1 Block; 6: copy a die relic ability) |
| `BoardGame:BurningBlood` | verified | rulebook v2.30 pp.3, 5 + Ironclad player board | End of combat: Heal 1 HP |

## Potions (21)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAncientPotion` | verified | compendium card images | |
| `BGAttackPotion` | verified | compendium card images | |
| `BGBlock Potion` | verified | compendium card images | |
| `BGBloodPotion` | verified | compendium card images | |
| `BGCunningPotion` | verified | compendium card images | |
| `BGDistilledChaos` | verified | compendium card images | |
| `BGElixirPotion` | verified | compendium card images | |
| `BGEnergy Potion` | verified | compendium card images | |
| `BGEntropicBrew` | verified | compendium card images | |
| `BGExplosive Potion` | verified | compendium card images | |
| `BGFairyPotion` | verified | compendium card images | |
| `BGFearPotion` | verified | compendium card images | |
| `BGFire Potion` | verified | compendium card images | |
| `BGGamblersBrew` | verified | compendium card images | |
| `BGGhostInAJar` | verified | compendium card images | |
| `BGLiquidMemories` | verified | compendium card images | |
| `BGSkillPotion` | verified | compendium card images | |
| `BGSneckoOil` | verified | compendium card images | |
| `BGSteroidPotion` | verified | compendium card images | |
| `BGSwift Potion` | verified | compendium card images | |
| `BGWeak_Potion` | verified | compendium card images | |

## Monsters (140)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAcidSlime_L` | verified | physical retail Act I monster photo |  |
| `BGAcidSlime_L_a7` | verified | physical retail Act I monster photo | A7 badge confirmed |
| `BGAcidSlime_L_hard_4SW` | verified | physical retail Act I summon photo | 12 HP track confirmed |
| `BGAcidSlime_L_hard_4SW_a10` | verified | physical retail A10 Slime Boss photo | Fixed A10 Slime Boss split to grant 1 Strength total (removed duplicate `on_arrival`) |
| `BGAcidSlime_L_hard_SW4` | verified | physical retail Act I summon photo | 12 HP track confirmed |
| `BGAcidSlime_L_hard_SW4_a10` | verified | physical retail A10 Slime Boss photo | Fixed A10 Slime Boss split to grant 1 Strength total (removed duplicate `on_arrival`) |
| `BGAcidSlime_L_hard_W4S` | verified | physical retail Act I summon photo | 12 HP track confirmed (2 physical copies) |
| `BGAcidSlime_L_hard_W4S_a10` | verified | physical retail A10 Slime Boss photo | Fixed A10 Slime Boss split to grant 1 Strength total (removed duplicate `on_arrival`) |
| `BGAcidSlime_M_ALC` | verified | physical retail Act I summon photo |  |
| `BGAcidSlime_M_CAL` | verified | physical retail Act I summon photo |  |
| `BGAcidSlime_M_LAC` | verified | physical retail Act I summon photo |  |
| `BGAcidSlime_M_LCA` | verified | physical retail Act I summon photo |  |
| `BGAwakenedOne` | verified | physical retail A0 Boss photo |  |
| `BGAwakenedOne2` | verified | physical retail A0 Boss photo | `Void` passive on Slimed confirmed |
| `BGAwakenedOne2_a10` | verified | physical retail A10 Boss photo | A10 badge, `Void`, and `Rebirth` confirmed |
| `BGAwakenedOne_a10` | verified | physical retail A10 Boss photo | A10 badge confirmed |
| `BGBlueSlaver_W2d` | verified | physical retail Act II summon photo | `[3][4]` deals `3 [Hit]` |
| `BGBlueSlaver_W3D` | verified | physical retail Act I monster photo | Printed `[5][6]` is `2 [Hit] [Daze]` |
| `BGBookOfStabbing` | verified | physical retail Act II elite photo | Single-hit move is `[Party] 3 [Hit] [Strength]` |
| `BGBookOfStabbing_a1` | verified | physical retail Act II elite photo | A1 badge confirmed; single-hit move is `[Party] 3 [Hit] [Strength]` |
| `BGBookOfStabbing_a12` | verified | physical retail Act II elite photo | A12 badge confirmed; single-hit move is `[Party] 4 [Hit] [Strength]` |
| `BGBronzeAutomaton` | verified | physical retail A0 Boss photo |  |
| `BGBronzeAutomaton_a10` | verified | physical retail A10 Boss photo | A10 badge & 2 Gold reward confirmed |
| `BGBronzeOrb_3BD` | verified | physical retail Act II summon photo | 19 HP, `2 [Hit] [Daze]`, `3 [Block] to Automaton.` confirmed |
| `BGBronzeOrb_3DB` | verified | physical retail Act II summon photo | 19 HP, `2 [Hit] [Daze]`, `3 [Block] to Automaton.` confirmed |
| `BGBronzeOrb_B3D` | verified | physical retail Act II summon photo | 19 HP, `2 [Hit] [Daze]`, `3 [Block] to Automaton.` confirmed |
| `BGBronzeOrb_DB3` | verified | physical retail Act II summon photo | 19 HP, `2 [Hit] [Daze]`, `3 [Block] to Automaton.` confirmed |
| `BGByrd_1S3_5` | verified | physical retail Act II monster photo |  |
| `BGByrd_31S_4` | verified | physical retail Act II summon photo |  |
| `BGByrd_S13_4` | verified | physical retail Act II summon photo |  |
| `BGByrd_S31_4` | verified | physical retail Act II summon photo |  |
| `BGCenturion_3B` | verified | physical retail Act II monster photo |  |
| `BGCenturion_B3` | verified | physical retail Act II monster photo |  |
| `BGChamp` | verified | physical retail A0 Boss photo |  |
| `BGChamp_a10` | verified | physical retail A10 Boss photo | A10 badge, 2 Gold reward, and 45 HP/player Anger heal verified |
| `BGChosen` | verified | physical retail Act II monster photo |  |
| `BGChosen_hp16` | verified | physical retail Act II monster photo |  |
| `BGCorruptHeart` | verified | physical retail A0 Boss photo | 3 Beat of Death cube slots and Move 3 `[Party] 2 [Hit] 2 [Hit] 2 [Hit]` verified |
| `BGCorruptHeart_a11` | verified | physical retail A11 Boss photo | A11 badge, 5 Beat of Death cube slots, and Move 3 `[Party] 2 [Hit] 2 [Hit] 2 [Hit]` verified |
| `BGCultist` | verified | physical retail Act I monster photo |  |
| `BGDarkling_----` | n/a | physical retail Act III monster audit | Frozen legacy Python alternating variant; not a printed retail card |
| `BGDarkling_2S3` | verified | physical retail Act III monster photo | Printed `[5][6]` is `3 [Hit] Heals 2 HP.` |
| `BGDarkling_32S` | verified | physical retail Act III summon photo | Printed `[1][2]` is `3 [Hit] Heals 2 HP.` |
| `BGDarkling_S32` | verified | physical retail Act III summon photo | Printed `[3][4]` is `3 [Hit] Heals 2 HP.` |
| `BGDeca` | verified | physical retail A0 Boss photo |  |
| `BGDeca_a10` | verified | physical retail A10 Boss photo | A10 badge confirmed |
| `BGDonu` | verified | physical retail A0 Boss photo |  |
| `BGDonu_a10` | verified | physical retail A10 Boss photo | A10 badge confirmed |
| `BGExploder` | verified | physical retail Act III monster & summon photos | Base and A7 confirmed |
| `BGFungiBeast_21S` | verified | physical retail Act I monster photo | 6 HP encounter track confirmed |
| `BGFungiBeast_S21` | verified | physical retail Act I summon photo | 5 HP confirmed |
| `BGFungiBeast_s2!` | verified | physical retail Act II summon photo | A7 badge confirmed (6 HP) |
| `BGGiantHead` | verified | physical retail Act III elite photo |  |
| `BGGiantHead_a1` | verified | physical retail Act III elite photo | A1 badge confirmed |
| `BGGiantHead_a12` | verified | physical retail Act III elite photo | A12 badge confirmed |
| `BGGreenLouse_1W2` | verified | physical retail Act I summon photo |  |
| `BGGreenLouse_21W` | verified | physical retail Act I summon photo |  |
| `BGGremlinAngry` | verified | physical retail Act I summon photo | Printed as `Mad Gremlin` (5 HP summon) |
| `BGGremlinAngry_leader` | verified | physical retail Act I monster photo | Printed as `Mad Gremlin` (4 HP) |
| `BGGremlinFat` | verified | physical retail Act I summon photo |  |
| `BGGremlinLeader` | verified | physical retail Act II elite photo |  |
| `BGGremlinLeader_a1` | verified | physical retail Act II elite photo | A1 badge confirmed |
| `BGGremlinLeader_a12` | verified | physical retail Act II elite photo | A12 badge confirmed |
| `BGGremlinNob` | verified | physical retail Act I elite photo |  |
| `BGGremlinNob_a1` | verified | physical retail Act I elite photo | A1 badge confirmed |
| `BGGremlinNob_a12` | verified | physical retail Act I elite photo | A12 badge confirmed |
| `BGGremlinSneaky` | verified | physical retail Act I summon photo |  |
| `BGGremlinSneaky_leader` | verified | physical retail Act I monster photo |  |
| `BGGremlinWizard` | verified | physical retail Act I summon photo |  |
| `BGHealer_2SH` | verified | physical retail Act II summon photo | Printed as `Mystic` |
| `BGHealer_H2S` | verified | physical retail Act II summon photo | Printed as `Mystic` |
| `BGHexaghost` | verified | physical retail A0 Boss photo |  |
| `BGHexaghost_a10` | verified | physical retail A10 Boss photo | A10 badge & 2 Gold reward confirmed |
| `BGJawWorm` | verified | physical retail Act I entry photo |  |
| `BGJawWorm_d1` | verified | physical retail Act I monster photo |  |
| `BGJawWorm_d2_ASD` | verified | physical retail Act III summon photo |  |
| `BGJawWorm_d2_DAS` | verified | physical retail Act III summon photo |  |
| `BGJawWorm_d2_SDA` | verified | physical retail Act III monster photo |  |
| `BGJawWorm_d3` | verified | physical retail Act I monster photo | A7 badge confirmed |
| `BGLagavulin` | verified | physical retail Act I elite photo |  |
| `BGLagavulin_a1` | verified | physical retail Act I elite photo | A1 badge confirmed |
| `BGLagavulin_a12` | verified | physical retail Act I elite photo | A12 badge confirmed |
| `BGLooter` | verified | physical retail Act I monster photo |  |
| `BGLooter_a7` | verified | physical retail Act I monster photo | A7 badge confirmed |
| `BGLooter_hard` | verified | physical retail Act II monster photo | 10 HP confirmed (2 physical copies) |
| `BGMaw` | verified | physical retail Act III monster photo | 28 HP, Base Slam `6 [Hit]` confirmed |
| `BGMaw_a7` | verified | physical retail Act III monster photo | A7 badge, 28 HP, Slam `8 [Hit]` confirmed |
| `BGMugger` | verified | physical retail Act II summon photo | 12 HP confirmed (2 physical copies) |
| `BGNemesis` | verified | physical retail Act III elite photo |  |
| `BGNemesis_a1` | verified | physical retail Act III elite photo | A1 badge confirmed |
| `BGNemesis_a12` | verified | physical retail Act III elite photo | A12 badge confirmed |
| `BGOrb Walker_23` | verified | physical retail Act III monster photo | 22 HP; `2 [Hit] + 2 Str`, `3 [Hit] + Daze + 1 Str` confirmed |
| `BGOrb Walker_32` | verified | physical retail Act III monster photo | 22 HP; `3 [Hit] + Daze + 1 Str`, `2 [Hit] + 2 Str` confirmed |
| `BGRedLouse_21S` | verified | physical retail Act I summon photo |  |
| `BGRedLouse_S21` | verified | physical retail Act I entry photo |  |
| `BGRedLouse_hard_S22` | verified | physical retail Act I monster photo |  |
| `BGRedSlaver` | verified | physical retail Act I monster photo | Printed `[3][4]` is `2 [Hit] [Vulnerable] Acts last.` and `[1][2]` is `2 [Hit] [Daze]` |
| `BGReptomancer` | verified | physical retail Act III elite photo |  |
| `BGReptomancer_a1` | verified | physical retail Act III elite photo | A1 badge confirmed |
| `BGReptomancer_a12` | verified | physical retail Act III elite photo | A12 badge confirmed |
| `BGRepulsor_3D` | verified | physical retail Act III summon photo |  |
| `BGRepulsor_D3` | verified | physical retail Act III monster photo | Base and A7 confirmed |
| `BGSentry_2D` | verified | physical retail Act I elite photo |  |
| `BGSentry_2D_a1` | verified | physical retail Act I elite photo | A1 badge confirmed |
| `BGSentry_2D_a12` | verified | physical retail Act I elite photo | A12 badge confirmed |
| `BGSentry_3D` | verified | physical retail Act I summon photo | Printed as `Sentry B` |
| `BGSentry_D3` | verified | physical retail Act I summon photo | Printed as `Sentry A` |
| `BGSerpent` | verified | physical retail Act III monster photo | Printed as `Spire Growth` (28 HP) |
| `BGShelledParasite` | verified | physical retail Act II monster photo | 18 HP confirmed |
| `BGShelledParasite_a7` | verified | physical retail Act II monster photo | A7 badge, 16 HP confirmed; no printed Vulnerable-watcher text on card |
| `BGSlaverBoss` | verified | physical retail Act II elite photo | Printed as `Taskmaster` |
| `BGSlaverBoss_a1` | verified | physical retail Act II elite photo | A1 badge; 15 solo HP; Grey is `[Party] 1 [Hit]`; Red loops `[Party] 2 [Hit] [1 Daze] [Strength]` |
| `BGSlaverBoss_a12` | verified | physical retail Act II elite photo | A12 badge; Red is `[Party] 1 [Hit] [1 Daze] [Strength]` |
| `BGSlimeBoss` | verified | physical retail A0 Boss photo | Split `"On death"` wording confirmed |
| `BGSlimeBoss_a10` | verified | physical retail A10 Boss photo | A10 badge, 2 Gold reward, and 1 Strength Large Slime split verified |
| `BGSnakeDagger` | verified | physical retail Act III summon photo | Printed as `Dagger` (5 HP, 8 physical copies) |
| `BGSnakePlant` | verified | physical retail Act II monster photo | 17 HP confirmed |
| `BGSnakePlant_A7` | verified | physical retail Act II monster photo | A7 badge, 17 HP confirmed |
| `BGSnecko` | verified | physical retail Act II monster photo | 23 HP and Confused wording confirmed |
| `BGSphericGuardian` | verified | physical retail Act II monster photo | Base and A7 confirmed |
| `BGSpikeSlime_M_2DV` | verified | physical retail Act I summon photo |  |
| `BGSpikeSlime_M_DV2` | verified | physical retail Act I summon photo |  |
| `BGSpikeSlime_M_V2D` | verified | physical retail Act I summon photo |  |
| `BGSpikeSlime_M_VD2` | verified | physical retail Act I summon photo |  |
| `BGSpikeSlime_S` | verified | physical retail Act I entry & monster photos |  |
| `BGSpiker_2T` | verified | physical retail Act III summon photo | 10 HP, 5 Thorns cube slots confirmed |
| `BGSpiker_T2` | verified | physical retail Act III summon photo | 10 HP, 5 Thorns cube slots confirmed |
| `BGSpireShield` | verified | physical retail A11 Act IV photo | A11 badge confirmed |
| `BGSpireSpear` | verified | physical retail A11 Act IV photo | A11 badge confirmed |
| `BGTestLouse_1W2` | n/a | physical retail Act I monster audit | Frozen fixture-only test Louse variant; not a printed retail card |
| `BGTestLouse_21W` | n/a | physical retail Act I monster audit | Frozen fixture-only test Louse variant; not a printed retail card |
| `BGTheCollector` | verified | physical retail A0 Boss photo | Grey curse move `:party` targeting aligned |
| `BGTheCollector_a10` | verified | physical retail A10 Boss photo | A10 badge, 2 Gold reward, and `:party` targeting verified |
| `BGTheGuardian` | verified | physical retail A0 Boss photo |  |
| `BGTheGuardian_a10` | verified | physical retail A10 Boss photo | A10 badge & 2 Gold reward confirmed |
| `BGTimeEater` | verified | physical retail A0 Boss photo | Clock `5/4/3` and `3 Slimed` `:party` targeting verified |
| `BGTimeEater_a10` | verified | physical retail A10 Boss photo | A10 badge, 64 HP, 32 HP Haste heal, and `:party` targeting verified |
| `BGTorchHead` | verified | physical retail Act II summon photo | 9 HP confirmed (8 physical copies) |
| `BGTransient` | verified | physical retail Act III monster photo | 99 HP confirmed |
| `BGWrithingMass` | verified | physical retail Act III monster photo | 27 HP and all 6 die faces confirmed |

## Encounters (64)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGCultist` | verified | physical retail Act I entry photo |  |
| `BoardGame:2 Louse` | verified | physical retail Act I entry photo |  |
| `BoardGame:3 Byrds` | verified | physical retail Act II monster photo |  |
| `BoardGame:3 Cultists` | verified | physical retail Act II monster photo |  |
| `BoardGame:3 Darklings` | verified | physical retail Act III monster photo | Lineup and rewards verified. Each Darkling heals 2 HP after its `3 [Hit]` action. |
| `BoardGame:3 Louse (Hard)` | verified | physical retail Act I monster photo |  |
| `BoardGame:3 Sentries` | verified | physical retail Act I elite photo | Base, A1, and A12 verified |
| `BoardGame:A7 Exploder and Friends` | verified | physical retail Act III monster photo | A7 badge confirmed |
| `BoardGame:A7 Jaw Worm and Spike Slime` | verified | physical retail Act I monster photo | A7 badge confirmed |
| `BoardGame:A7 Looter and Acid Slime` | verified | physical retail Act I monster photo | A7 badge confirmed |
| `BoardGame:A7 Repulsor and Friends` | verified | physical retail Act III monster photo | A7 badge confirmed |
| `BoardGame:A7 Shelled Parasite and Fungi Beast` | verified | physical retail Act II monster photo | A7 badge confirmed |
| `BoardGame:A7 Spheric Guardian and Sentry A` | verified | physical retail Act II monster photo | A7 badge confirmed |
| `BoardGame:Angry Gremlin Team` | verified | physical retail Act I monster photo | Lineup/rewards verified |
| `BoardGame:Another Looter (Hard)` | verified | physical retail Act II monster photo |  |
| `BoardGame:Automaton` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Awakened One` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Blue Slaver` | verified | physical retail Act I monster photo | Lineup/rewards verified |
| `BoardGame:Book of Stabbing` | verified | physical retail Act II elite photo | Base, A1, and A12 verified |
| `BoardGame:Centurion A` | verified | physical retail Act II monster photo |  |
| `BoardGame:Centurion B` | verified | physical retail Act II monster photo |  |
| `BoardGame:Champ` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Chosen and Byrd` | verified | physical retail Act II monster photo |  |
| `BoardGame:Chosen and Cultist` | verified | physical retail Act II monster photo |  |
| `BoardGame:Collector` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Cultist and Louse` | verified | physical retail Act I monster photo |  |
| `BoardGame:Cultist and SpikeSlime` | verified | physical retail Act I monster photo |  |
| `BoardGame:Donu and Deca` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Easy Small Slimes` | verified | physical retail Act I entry photo |  |
| `BoardGame:Exploder and Friends` | verified | physical retail Act III monster photo |  |
| `BoardGame:Fungi Beasts` | verified | physical retail Act I monster photo | Lineup/rewards verified |
| `BoardGame:Giant Head` | verified | physical retail Act III elite photo | Base, A1, and A12 verified |
| `BoardGame:Gremlin Leader` | verified | physical retail Act II elite photo | Base, A1, and A12 verified |
| `BoardGame:Gremlin Nob` | verified | physical retail Act I elite photo | Base, A1, and A12 verified |
| `BoardGame:Hexaghost` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Jaw Worm (Easy)` | verified | physical retail Act I entry photo |  |
| `BoardGame:Jaw Worm (Medium)` | verified | physical retail Act I monster photo |  |
| `BoardGame:Jaw Worms (Hard)` | verified | physical retail Act III monster & summon photos |  |
| `BoardGame:Lagavulin` | verified | physical retail Act I elite photo | Base, A1, and A12 verified |
| `BoardGame:Large Slime` | verified | physical retail Act I monster photo | Base and A7 verified |
| `BoardGame:Looter` | verified | physical retail Act I monster photo |  |
| `BoardGame:Looter (Hard)` | verified | physical retail Act II monster photo |  |
| `BoardGame:Maw` | verified | physical retail Act III monster photo | Base and A7 verified |
| `BoardGame:Nemesis` | verified | physical retail Act III elite photo | Base, A1, and A12 verified |
| `BoardGame:Orb Walker v2.3` | verified | physical retail Act III monster photo |  |
| `BoardGame:Orb Walker v3.2` | verified | physical retail Act III monster photo |  |
| `BoardGame:Red Slaver` | verified | physical retail Act I monster photo | Lineup/rewards verified |
| `BoardGame:Reptomancer` | verified | physical retail Act III elite photo | Base, A1, and A12 verified |
| `BoardGame:Repulsor and Friends` | verified | physical retail Act III monster photo |  |
| `BoardGame:Shelled Parasite` | verified | physical retail Act II monster photo |  |
| `BoardGame:Shield and Spear` | verified | physical retail A11 Act IV photo |  |
| `BoardGame:Slime Trio` | verified | physical retail Act I monster photo |  |
| `BoardGame:SlimeBoss` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:SnakePlant` | verified | physical retail Act II monster photo | Base and A7 verified |
| `BoardGame:Sneaky Gremlin Team` | verified | physical retail Act I monster photo |  |
| `BoardGame:Snecko` | verified | physical retail Act II monster photo |  |
| `BoardGame:SphericGuardian` | verified | physical retail Act II monster photo |  |
| `BoardGame:Spire Growth` | verified | physical retail Act III monster photo |  |
| `BoardGame:Taskmaster` | verified | physical retail Act II elite photo | Lineup and rewards verified; Taskmaster variants and Blue Slaver summon moves verified under Monsters |
| `BoardGame:The Heart` | verified | physical retail A0 & A11 Boss photos |  |
| `BoardGame:TheGuardian` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Time Eater` | verified | physical retail A0 & A10 Boss photos |  |
| `BoardGame:Transient` | verified | physical retail Act III monster photo |  |
| `BoardGame:Writhing Mass` | verified | physical retail Act III monster photo |  |

## Events (41)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGANoteForYourself` | verified | physical retail Act II & III event photos | Solo note: `[Exchange]` is multiplayer-only; `[Take]` matches |
| `BGAccursed Blacksmith` | verified | physical retail Act I event photo | Printed as `Ominous Forge`. `[Forge]` upgrades a card before losing 2 HP. |
| `BGBack to Basics` | verified | physical retail Act II event photo | Printed as `Ancient Writing` |
| `BGBeggar` | verified | physical retail Act II event photo | Printed as `Old Beggar` |
| `BGBig Fish` | verified | physical retail Act I event photo |  |
| `BGBonfire Elementals` | verified | physical retail Act I & III event photos | Printed as `Bonfire Spirits` |
| `BGColosseum` | verified | physical retail Act II event photo | `[Warm Up] Fight an Encounter` / `[Main Event] Fight an Elite`; no incidental potion beyond printed enemy rewards |
| `BGCursed Tome` | verified | physical retail Act II event photo | `[Take]` resolves the rare reward before the Curse, `[Read]` grants a random rare before losing 2 HP, and `[Skim]` resolves the normal Card Reward before losing 1 HP. |
| `BGDeadAdventurer` | verified | physical retail Act I event photo | A3 badge confirmed. The first `?` automatically redraws. `[1][2] Fight a [Elite]` uses the drawn Elite's reward definition. |
| `BGDesigner` | verified | physical retail Act II event photo | Printed as `Designer In-Spire` |
| `BGDrug Dealer` | verified | physical retail Act II event photo | Printed as `Augmenter`. `[Drink Vial]` upgrades one card before losing 1 HP. `[Become Test Subject]` transforms two cards before losing 2 HP. |
| `BGFaceTrader` | verified | physical retail Act III event photo | Solo note: `[Exchange]` is multiplayer-only; `[Take and Give]` matches |
| `BGFalling` | verified | physical retail Act III event photo |  |
| `BGForgottenAltar` | verified | physical retail Act II event photo | A3 badge confirmed; `[Sacrifice] Lose 2 HP.` direct HP loss confirmed |
| `BGGolden Idol` | verified | physical retail Act I event photo | Printed as `Ancient Temple`. `[Go Inside]` offers the relic before losing 1 HP directly. |
| `BGGolden Shrine` | verified | physical retail Act II event photo |  |
| `BGGolden Wing` | verified | physical retail Act I event photo | Printed as `Wing Statue`; `[Pray] Remove a card. Lose 2 HP.` confirmed |
| `BGHallwayEncounter` | verified | physical retail Act I–III event photos | Printed as `Encounter!` (2× A3 Act I, 2× A3 Act II, 1× A3 Act III); first-`?` redraw only on Act I copies |
| `BGKnowing Skull` | verified | physical retail Act II event photo |  |
| `BGLab` | verified | physical retail Act I event photo |  |
| `BGLiving Wall` | verified | physical retail Act I event photo |  |
| `BGMerchantEncounter` | verified | physical retail Act I–III event photos | Printed as `The Merchant` (1× A3 per Act); first-`?` redraw only on Act I copy |
| `BGMindBloom` | verified | physical retail Act III event photo | `[War]` grants a Relic and a normal Card Reward for winning the random Act I Boss fight. |
| `BGNloth` | verified | physical retail Act II event photo |  |
| `BGPurificationShrine` | verified | physical retail Act III event photo | Printed as `Purifier` |
| `BGScrap Ooze` | verified | physical retail Act I event photo | A3 badge confirmed; `Lose 1 HP.` confirmed |
| `BGSecretPortal` | verified | physical retail Act III event photo |  |
| `BGSensoryStone` | verified | physical retail Act III event photo | Colorless-unlock padlock confirmed |
| `BGThe Cleric` | verified | physical retail Act I event photo |  |
| `BGThe Library` | verified | physical retail Act I event photo | `[Sleep] Heal 3 HP.` confirmed (not "Rest"; no Rest-relic interaction) |
| `BGThe Woman in Blue` | verified | physical retail Act II event photo | `[Buy 1]` costs 1 Gold and `[Buy 2]` costs 2 Gold. `[Leave]` loses 1 HP. |
| `BGTheJoust` | verified | physical retail Act II event photo |  |
| `BGTheMausoleum` | verified | physical retail Act II event photo | A3 badge confirmed |
| `BGTheMoaiHead` | verified | physical retail Act III event photo | `[Offer] Lose [Relic]. Gain gold equal to its cost.` and `[Jump Inside] Heal to full HP. Then lose 2 HP.` confirmed |
| `BGTombRedMask` | verified | physical retail Act III event photo |  |
| `BGTransmorgrifier` | verified | physical retail Act I event photo | `[Sacrifice]` transforms two cards before gaining a Curse. |
| `BGUpgrade Shrine` | verified | physical retail Act I event photo | `[Sacrifice]` upgrades two random cards before losing 2 HP. |
| `BGWeMeetAgain` | verified | physical retail Act II event photo |  |
| `BGWheel of Change` | verified | physical retail Act I–III event photos | Faces 1–6 heal to full HP, gain a Curse, remove a card, offer a relic, gain 4 Gold, and lose 2 HP respectively. |
| `BGWindingHalls` | verified | physical retail Act III event photo |  |
| `BGWorldOfGoop` | verified | physical retail Act I event photo | A3 badge confirmed; `[Gather Gold] Gain 3 Gold. Lose 2 HP.` confirmed |

## Neow blessings (20)

All 20 printed faces share the red opener `Gain [3 Gold] [Card Reward]. Then choose an option below...`. The simulator grants the Gold before opening the card offer.

| Blessing | Status | Source | Notes |
| --- | --- | --- | --- |
| Neow #1: `-= -t DX` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #2: `-u -r DX` | verified | physical retail deck photo | |
| Neow #3: `-u -? CX` | verified | physical retail deck photo | |
| Neow #4: `-= -r D!` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #5: `-u -P C!` | verified | physical retail deck photo | |
| Neow #6: `-5 -? G!` | verified | physical retail deck photo | |
| Neow #7: `-= -? G%` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #8: `-u -5 C%` | verified | physical retail deck photo | |
| Neow #9: `-P -c G%` | verified | physical retail deck photo | |
| Neow #10: `-r -t D%` | verified | physical retail deck photo | |
| Neow #11: `-= -u GR` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #12: `-t -5 GR` | verified | physical retail deck photo | |
| Neow #13: `-? -c DR` | verified | physical retail deck photo | |
| Neow #14: `-? -t CU` | verified | physical retail deck photo | |
| Neow #15: `-r -5 GU` | verified | physical retail deck photo | |
| Neow #16: `-u -P DU` | verified | physical retail deck photo | |
| Neow #17: `-= -P CT` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #18: `-r -t 3T` | verified | physical retail deck photo | |
| Neow #19: `-t -5 C)` | verified | physical retail deck photo | Padlock (colorless unlock) confirmed |
| Neow #20: `-r -P CW` | verified | physical retail deck photo | Printed order is `Gain [5 Gold] [Card Reward]. Gain a Curse.` |

## Runtime effects & enemy abilities (97)

The simulator's internal `Powers` registry holds both player-card/item runtime
effects and enemy passive abilities/combat markers. Board-game "Powers in play"
(physical Power cards on a player's mat) are tracked separately in the engine.

### Player-card & item runtime effects (66)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAccuracy` | verified | compendium card images | Parent: `BGAccuracy` |
| `BGAmplifyPower` | verified | compendium card images | Parent: `BGAmplify` |
| `BGApotheosisPower` | verified | compendium card images | Parent: `BGApotheosis` |
| `BGBattleHymnPower` | verified | compendium card images | Parent: `BGBattleHymn` |
| `BGBerserk` | verified | compendium card images | Parent: `BGBerserk` |
| `BGCombust` | verified | compendium card images | Parent: `BGCombust` |
| `BGConclusionPower` | verified | compendium card images | Parents: `BGConclude`, `BGMeditate` (Cunning Potion remains legal; see Rulebook v2.30 & gameplay rulings) |
| `BGConjureBladePower` | verified | compendium card images | Parent: `BGConjureBlade` |
| `BGCorruptionPower` | verified | compendium card images | Parent: `BGCorruption` |
| `BGDark Embrace` | verified | rulebook v2.30 p.18 FAQ + compendium card images | Parent: `BGDark Embrace` |
| `BGDevaFormPower` | verified | compendium card images | Parent: `BGDevaForm` |
| `BGDevotionPower` | verified | compendium card images | Parent: `BGDevotion` |
| `BGDexterity` | verified | compendium card images | Parent: `BGFootwork` |
| `BGDistractionPower` | verified | compendium card images | Parent: `BGDistraction` |
| `BGDouble Attack` | verified | compendium card images | Parents: `BGDouble Tap`, `Attack Potion`, `BGNecronomicon` |
| `BGElectroPower` | verified | compendium card images | Parent: `BGElectrodynamics` |
| `BGEnergyUpPower` | verified | compendium card images | Parent: `BGFusion` |
| `BGEstablishmentPower` | verified | compendium card images | Parent: `BGEstablishment` |
| `BGForesightPower` | verified | compendium card images | Parent: `BGForesight` |
| `BGFreeAttackPower` | verified | compendium card images | Parent: `BGSwivel` |
| `BGFreeCardPower` | verified | compendium card images | Parent: `BGMadness` |
| `BGInfinite Blades` | verified | compendium card images | Parent: `BGInfinite Blades` |
| `BGIntangible` | verified | compendium card images | Parents: `BGGhostly` (Apparition), `BGWraithForm`, `Ghost in a Jar`, `BGIncense Burner` |
| `BGJuggernaut` | verified | compendium card images | Parent: `BGJuggernaut` |
| `BGLikeWaterPower` | verified | compendium card images | Parent: `BGLikeWater` |
| `BGLoopPower` | verified | compendium card images | Parent: `BGLoop` (base) |
| `BGLoopPower+` | verified | compendium card images | Parent: `BGLoop` (upgrade) |
| `BGMayhemPower` | verified | compendium card images | Parent: `BGMayhem`; trigger fixed to `:turn_start` (`30519fbb`) |
| `BGNoxiousFumes` | verified | compendium card images | Parent: `BGNoxiousFumes` (base) |
| `BGNoxiousFumesAOE` | verified | compendium card images | Parent: `BGNoxiousFumes` (upgrade) |
| `BGOmegaPower` | verified | compendium card images | Parent: `BGOmega` |
| `BGOrbEndOfTurnPower` | verified | compendium card images | Parent: `BGDefragment` |
| `BGOrbEvokePower` | verified | compendium card images | Parent: `BGConsume` |
| `BGPanachePower` | verified | compendium card images | Parent: `BGPanache` |
| `BGRushdownPower` | verified | compendium card images | Parent: `BGRushdown` |
| `BGSadisticPower` | verified | compendium card images | Parent: `BGSadistic Nature` (cost fixed `fb257007`) |
| `BGSimmeringFuryPower` | verified | compendium card images | Parent: `BGSimmeringFury` |
| `BGStaticDischargePower` | verified | compendium card images | Parent: `BGStaticDischarge` |
| `BGStormPower` | verified | compendium card images | Parent: `BGStorm` (base) |
| `BGStormPower+` | verified | compendium card images | Parent: `BGStorm` (upgrade) |
| `BGStudyPower` | verified | compendium card images | Parent: `BGStudy` |
| `BGTemporaryRetainCardsPower` | verified | compendium card images | Parent: `BGEquilibrium` |
| `BGTheBomb:10` | verified | compendium card images | Parent: `BGThe Bomb` (base) |
| `BGTheBomb:12` | verified | compendium card images | Parent: `BGThe Bomb` (upgrade) |
| `BGTripleAttackPower` | verified | compendium card images | Parent: `BGBlasphemy` |
| `BGWraithFormPower` | verified | compendium card images | Parent: `BGWraithForm` |
| `Barricade` | verified | compendium card images | Parent: `BGBarricade` (also reused for Spheric Guardian Block retention) |
| `BoardGame:BGAThousandCutsPower` | verified | compendium card images | Parent: `BGAThousandCuts` |
| `BoardGame:BGAfterImagePower` | verified | compendium card images | Parent: `BGAfterImage` |
| `BoardGame:BGBurstPower` | verified | compendium card images | Parents: `BGBurst`, `Skill Potion` |
| `BoardGame:BGCorpseExplosionPower` | verified | compendium card images | Parent: `BGCorpseExplosion` (see Open rulings) |
| `BoardGame:BGEchoFormPower` | verified | compendium card images | Parent: `BGEchoForm` |
| `BoardGame:BGEnvenomPower` | verified | compendium card images | Parent: `BGEnvenom` |
| `ClawDamage` | verified | compendium card images | Parents: `BGClaw`, `BGClaw2` (`BGClaw+` fixed `fb257007`) |
| `Demon Form` | verified | compendium card images | Parent: `BGDemon Form` |
| `Evolve` | verified | compendium card images | Parent: `BGEvolve` |
| `Feel No Pain` | verified | compendium card images | Parent: `BGFeel No Pain` |
| `Fire Breathing` | verified | compendium card images | Parent: `BGFire Breathing` |
| `Heatsink` | verified | compendium card images | Parent: `BGHeatsinks` (base; see Open rulings) |
| `Heatsink+` | verified | compendium card images | Parent: `BGHeatsinks` (upgrade; see Open rulings) |
| `MachineLearning` | verified | compendium card images | Parent: `BGMachineLearning` |
| `MentalFortressPower` | verified | compendium card images | Parent: `BGMentalFortress` |
| `Metallicize` | verified | compendium card images | Parent: `BGMetallicize` |
| `NirvanaPower` | verified | compendium card images | Parent: `BGNirvana` |
| `RetainCard` | verified | compendium card images | Parent: `BGWellLaidPlans` |
| `ToolsOfTheTrade` | verified | compendium card images | Parent: `BGToolsOfTheTrade` |

### Enemy abilities & combat markers (31)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `Angry` | verified | physical retail Act I monster/summon photos | Enemy: Mad Gremlin (`Whenever this enemy takes damage from [Hit], [Strength].`) |
| `BGAnger` | verified | physical retail Act I elite photo | Enemy: Gremlin Nob (`Enraged: After you play a Skill, you take 1 damage.`) |
| `BGBeatOfDeathPower` | verified | physical retail A0 & A11 Heart photos | Enemy: Corrupt Heart (3 red cube slots on A0, 5 on A11) |
| `BGChampPhase2WarningPower` | verified | physical retail A0 & A10 Champ photos | Enemy: The Champ (40 HP/player on A0, 45 HP/player on A10) |
| `BGConfusion` | verified | physical retail Act II monster photo | Enemy: Snecko (`Start of turn: If Snecko is in your row, the first card you play this turn costs the Confused value.`) |
| `BGCuriosityPower` | verified | physical retail A0 & A10 Awakened One photos | Enemy: Awakened One (`Each [Hit] deals extra damage to you equal to how many Powers you have in play.`) |
| `BGCurl Up` | verified | physical retail Act I monster/summon photos | Enemy: Green / Red Louse (`The first time Louse takes damage, it gets 2 [Block].`) |
| `BGDifferentRowsPower` | verified | physical retail A11 Shield & Spear photo | Enemy: Spire Shield & Spire Spear (`Place in the top/bottom 2 rows.`) |
| `BGFlight` | verified | physical retail Act II monster/summon photos | Enemy: Byrd (`Byrd takes a max of 1 damage from each [Hit].`) |
| `BGIntangibleEnemy` | verified | physical retail Act III elite photo | Enemy: Nemesis (`Nemesis can't lose HP if the cube is on this action.`) |
| `BGInvinciblePower` | verified | physical retail A0 & A11 Heart photos | Enemy: Corrupt Heart (`can't gain [Weak] or go below 50/60 HP per player.`) |
| `BGMode Shift` | verified | physical retail A0 & A10 Guardian photos | Enemy: The Guardian (`If The Guardian starts its turn with no [Block], it doesn't attack this turn and enters Defensive Mode at start of next round.`) |
| `BGOrbWalkerPower` | verified | physical retail Act III monster photo | Enemy: Orb Walker (`2 [Hit] + 2 Str` / `3 [Hit] + Daze + 1 Str`) |
| `BGPainful Stabs` | verified | physical retail Act II elite photo | Enemy: Book of Stabbing (`After Book of Stabbing acts, gain [Daze] if it dealt unblocked damage to you.`) |
| `BGReactivePower` | verified | physical retail Act III monster photo | Enemy: Writhing Mass (`When you damage Writhing Mass with an Attack, roll the die. (Don't trigger relics. ALL enemy die actions change.)`) |
| `BGRegrowPower` | verified | physical retail Act III monster/summon photos | Enemy: Darkling (`At start of round, return all dead Darklings to play with 4 HP.`) |
| `BGShiftingPower` | verified | physical retail Act III monster photo | Enemy: Transient (`When Transient loses HP, the player in its row gains that much [Block].`) |
| `BGSlowPower` | verified | physical retail Act III elite photo | Enemy: Giant Head (`Giant Head takes +1 damage from all [Hit].`) |
| `BGSpiker` | verified | physical retail Act III summon photo | Enemy: Spiker (`After you play an Attack against Spiker, take 1 damage per cube. Start of combat: Add 1 cube.` — 5 red cube slots printed) |
| `BGSpore Cloud` | verified | physical retail Act I monster/summon photos | Enemy: Fungi Beast (`On death, [Vulnerable].`) |
| `BGSurroundedPower` | verified | physical retail A11 Shield & Spear photo | Enemy: Spire Shield & Spire Spear (`After start of turn effects, players can switch rows. Then they're immediately targeted by the Facing ability from the enemy in their row.`) |
| `BGThieveryPower` | verified | physical retail Act I & II monster/summon photos | Enemy: Looter / Mugger (`Lose [2 Gold]. Looter/Mugger leaves combat.`) |
| `BGTimeEaterPhase2WarningPower` | verified | physical retail A0 & A10 Time Eater photos | Enemy: Time Eater (`heals 30/32 HP per player, gains [Strength], and remove all [Weak][Vulnerable] tokens`) |
| `BGTimeWarpPower` | verified | physical retail A0 & A10 Time Eater photos | Enemy: Time Eater (`can't play more cards this turn than the number in the clock (include [Slimed], exclude [Shiv]).`) |
| `BoardGame:BGZeroDamagePower` | verified | physical retail A11 Spire Shield photo | Enemy: Spire Shield (`Damage you deal this turn is reduced to 0.`) |
| `Explosive` | verified | physical retail Act III monster/summon photos | Enemy: Exploder (`[Party] 10 [Hit] Exploder dies.`) |
| `Fading` | verified | physical retail Act III monster photo | Enemy: Transient (`15 [Hit] Transient dies.`) |
| `Ritual` | verified | physical retail Act I monster photo | Enemy: Cultist (`1 [Hit] [Strength]`) |
| `Sharp Hide` | verified | physical retail A0 & A10 Guardian photos | Enemy: The Guardian (`While in Defensive Mode, after you play an Attack, take 1 damage.`) |
| `Split` | verified | physical retail A0 & A10 Slime Boss photos | Enemy: Slime Boss (`On death, at start of next round, summon a Large Slime, Acid Slime, and Spike Slime (in that order) ...`; A10 adds `1 Strength` to Large Slimes) |
| `Unawakened` | verified | physical retail A0 & A10 Awakened One photos | Enemy: Awakened One (`On death, summon Awakened One: Phase 2 at the start of next round.`) |
