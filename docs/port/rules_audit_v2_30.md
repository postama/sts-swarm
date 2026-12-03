# Rules Audit Fixes & Scope Cleanup (Elixir Simulator vs. Rulebook v2.30)

Apply the following scope reductions, rulebook bug fixes, and documentation updates to the Elixir simulator (`elixir/`), following `AGENTS.md` (separate commits per shared behavior/entity, focused behavioral tests, and `mix test` + `mix format --check-formatted` from `elixir/`).

All rule citations refer to `docs/rules/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf`.

---

## 1. Scope Reductions (Delete Completely)

Delete **Quick Start**, **Daily Climb**, and **Custom Runs** from the Elixir simulator, tests, codec/observations (where applicable), and port docs to reduce complexity:
- Remove `elixir/lib/spire/quick_start.ex`, `elixir/lib/spire/daily.ex`, `elixir/test/daily_test.exs`, and all Quick Start / Daily / Custom Run branches in `run.ex`, `run_rewards.ex`, `run_event.ex`, `run_items.ex`, `run_test.exs`, `run_progression_test.exs`, etc.
- Update `docs/port/README.md` and `docs/port/catalog/README.md` to reflect that Quick Start, Daily Climb, and Custom Runs are out of scope.

---

## 2. Rulebook Bugs to Fix (Ordered by Severity)

### High Severity

1. **Solo starting Gold is 1 instead of 2** (Rulebook p. 4 step 12, p. 5 #12)
   - `elixir/lib/spire/run.ex:95-96`: Grant `2` gold instead of `1` in `Run.board_game/4`.
   - Update existing test `elixir/test/run_test.exs:342` (currently asserts `gold == 1`).

2. **Loaded Die triggers 1 Block on `[4, 5]` instead of `[1, 2]`** (Rulebook pp. 5, 7)
   - `elixir/lib/spire/content/board_game/relics/loaded_die.ex:9`: Change `Relic.die_trigger(owner, [4, 5], block)` to `[1, 2]`.
   - Add a focused test verifying `[1, 2]` grants 1 Block and `[6]` can copy its own 1 Block ability or another die relic ability.

3. **Donu & Deca: Singular `EnemyLayout.boss` flips Turn 1 action order** (Rulebook pp. 11, 13)
   - `elixir/lib/spire/enemy_layout.ex:3,80-84,95` & `elixir/lib/spire/content/board_game/encounters.ex:140-141`: Support multiple Boss IDs in `EnemyLayout` (e.g., `bosses` list/set) so both `BGDeca` and `BGDonu` are treated as Bosses (in all rows, acting last) and preserve left-to-right order so Deca attacks (`3, 3`) before Donu buffs `+1 Strength`.
   - Add a focused Donu & Deca Turn 1 action-order test.

4. **Snecko (`BGConfusion`) cost override precedence violated by `:free` rules and `free_grants`** (Rulebook p. 18)
   - *"Your next card is played for the Snecko cost, regardless of other cost change effects."*
   - `elixir/lib/spire/card_play_rule.ex:61-75` & `elixir/lib/spire/card_cost.ex:51-60`: Ensure Snecko's `BGConfusion` numeric cost override takes precedence over `:free` rules (Madness, Swivel, Corruption) and `free_grants` (Bullet Time).
   - Add tests verifying `BGConfusion` overrides Madness, Swivel, Corruption, and Bullet Time.

5. **Act IV Elite (Shield & Spear): Cannot switch into an empty row after defeating one enemy** (Rulebook p. 18)
   - *"During the Act IV Elite combat, can you switch into an empty row? Yes."*
   - `elixir/lib/spire/combat.ex:290-291,1073-1087`: `facing_rows/1` currently derives legal rows only from living enemies in `facing_moves/1`. Keep a defeated Shield/Spear's row selectable as an empty row (applying no facing penalty when chosen).
   - Add a test in `elixir/test/enemy_layout_test.exs` covering switching into the empty row after killing Spire Spear or Spire Shield.

### Medium Severity

6. **Burning Elite marks an existing Elite token instead of replacing a dark-back Encounter token** (Rulebook p. 22)
   - *"Before map setup, replace an Encounter token with a dark back with the Burning Elite token. When you gain the Emerald Key, replace the Burning Elite token back with the Encounter token for future Acts."*
   - `elixir/lib/spire/run_map.ex:70-86` & `elixir/lib/spire/run.ex:1041-1048`: Track dark-back tokens (or replace a dark-back `:combat` token with a burning `:elite` token) before map setup, and revert it back to `:combat` after gaining the Emerald Key.

7. **Wrath end-of-turn 1 damage is forced after all other end-of-turn abilities** (Rulebook pp. 12, 17)
   - *"End of turn abilities trigger in any order players choose."*
   - `elixir/lib/spire/combat.ex:540-564,625-626,693-710`: Queue Wrath's 1 blockable end-of-turn damage in the player-selectable `:turn_end` reaction window rather than deferring it via `wrath_end_pending` after all other `:turn_end` reactions.
   - Update `elixir/test/stance_test.exs:122-173` (currently asserts fixed post-ability ordering).

8. **Autoplay effects (Mayhem / Distilled Chaos) Exhaust `Dazed` instead of discarding it** (Rulebook pp. 18, 24)
   - *"If an effect attempts to play an Unplayable card (like Distilled Chaos), that card has no effect and is discarded."*
   - `elixir/lib/spire/content/board_game/cards/dazed.ex:9` & `elixir/lib/spire/autoplay.ex:189`: Ensure unplayable `Dazed` is discarded on autoplay skip (while Havoc's explicit Exhaust still Exhausts it, and playable `Slimed` still Exhausts when played).
   - Add a focused test for Mayhem/Distilled Chaos hitting `Dazed`.

9. **Surplus Miracles above 5 convert to Energy on manual play** (Rulebook pp. 17–18)
   - *"You can't have more than 5 [Miracle] at once."* / *"If you run out of tokens, you can't gain or apply more tokens. The effect is ignored."*
   - `elixir/lib/spire/miracles.ex:19-46`: Cap Miracle gains at 5 and ignore surplus instead of converting excess Miracles into Energy.
   - Update `elixir/test/miracles_test.exs:46-79` and its fixture.

10. **Defect Orbs: Full-board Channel with exhausted cube supply ignores Channel instead of Evoking first** (Rulebook p. 16)
    - *"If you Channel an Orb and all Orb slots are full, Evoke any Orb, then place the Channeled Orb in its slot."*
    - `elixir/lib/spire/orbs.ex:168-175`: When Orb slots are full, Evoke the chosen Orb first (returning its cube to the supply) before checking cube availability to place the newly Channeled Orb (e.g., 3 Dark Orbs + Channel Dark should Evoke a Dark Orb and re-channel it).
    - Update `elixir/test/orbs_test.exs:60-71`.

11. **Neow's Blessing card is hidden until after the red Card Reward is resolved** (Rulebook p. 4 step 11)
    - *"Each player draws one Neow's Blessing card. Gain the reward in red, then choose one of the 3 rewards in blue."*
    - `elixir/lib/spire/run.ex:834-846`: Draw and expose the Neow's Blessing card (including its 3 blue choices) before the player resolves the red reward.
    - Update `elixir/test/run_test.exs:346`.

12. **Spurious Ascension 2 Taskmaster Elite variant (`BGSlaverBoss_a2`)** (Rulebook p. 20)
    - `elixir/lib/spire/content/board_game/encounters.ex:168-172` & `elixir/lib/spire/content/board_game/monsters/city.ex:75-84`: Remove the A2 Taskmaster variant (Harder Elites occur only at A1, A11 Act IV, and A12).

13. **Ascension 7 missing "Add the A7 Summons"** (Rulebook pp. 3, 20)
    - `elixir/lib/spire/content/board_game/encounters.ex:207-216`, `elixir/lib/spire/encounter_lineup.ex:9-33`, `elixir/lib/spire/content/board_game/monsters/summoners.ex:27-141`: Add the printed A7 Summons (Act II: 2, Act III: 1 per p. 3 components) when `ascension >= 7`.

14. **Start-of-turn Draw reactions delayed until after `:die_lock`** (Rulebook p. 12)
    - `elixir/lib/spire/combat.ex:610-611,819-831`: Resolve `:card_drawn` (e.g., Evolve, Fire Breathing, Void) and `:draw_pile_shuffled` (e.g., Sundial) reactions triggered during Step 2 (Draw) *before* advancing to Step 3 (Roll / `:die_modify` / `:die_lock`).

15. **Ethereal suppressed by temporary `retain_grants`** (Rulebook p. 24)
    - `elixir/lib/spire/card_abilities.ex:56-57`: Remove the `Condition.negate(Condition.card_retention_granted(owner, copy))` guards so Ethereal cards in hand at end of turn always Exhaust even if granted Retain (e.g., by Well-Laid Plans or Meditate). Keep the Dark Embrace `end_protected` exemption intact.

16. **Discard-pile cost queries apply player-level `CardPlayRule`s** (Rulebook p. 18)
    - `elixir/lib/spire/card_economy.ex:131`: When querying discard-pile card costs (e.g., `All for One`, `Scrape`), evaluate only the card's own dynamic cost (Streamline, Force Field, Blood for Blood, Masterful Stab), without applying player-level `CardPlayRule` overrides like Corruption or Swivel.

17. **Wrist Blade triggers on autoplayed Attacks regardless of Energy cost** (Rulebook p. 18)
    - `elixir/lib/spire/autoplay.ex:171`: Compute `fixed_zero` from the card's actual effective Energy cost (`== 0`), not `not is_struct(card.cost, Spire.CardCost)`, so playing a >0-cost Attack (e.g., Bludgeon) for free via Mayhem / Havoc / Distilled Chaos / Omniscience does not trigger Wrist Blade.

18. **Cap Gold at 70** (Rulebook p. 18 + physical 20×1 + 10×5 coin supply)
    - `elixir/lib/spire/actor.ex:128` & `elixir/lib/spire/resolver.ex:206-213`: Cap player Gold at `70` and ignore excess Gold gains.

### Low Severity & Code Hygiene

19. **Neow `G` ("Pay 3 Gold") missing `min_gold: 3`** (Rulebook p. 9)
    - `elixir/lib/spire/neow.ex:56`: Require `min_gold: 3` to select the `G` option.

20. **Summon pools (`enemy_pools`) not reset between combats in the same Act** (Rulebook p. 13)
    - `elixir/lib/spire/run.ex:666,696,779`: Reset `enemy_pools` at the end of each combat so Summons return to the Summons deck.

21. **`Note for Yourself` Prismatic Shard granting** (Rulebook p. 19)
    - `elixir/lib/spire/content/board_game/events/rewards.ex:103-115`: Grant `BGPrismaticShard` only when the player actually acquires a foreign card that uses Stances or Orbs (not unconditionally before `"defect"`, and do grant it if they gain a Watcher Stance card).

22. **Ascension validation accepts `0..20` instead of `0..13`** (Rulebook p. 20)
    - `elixir/lib/spire/run.ex:131`, `elixir/lib/spire/run_map.ex:58`, `elixir/lib/spire/encounter.ex:16`, `elixir/lib/spire/content/board_game/encounters.ex:225,230`: Restrict Ascension validation to `0..13`.

23. **`Autoplay.expand/3` `from: :draw` playability check ordering**
    - `elixir/lib/spire/autoplay.ex:88-105`: Check playability *before* moving the card from `:draw` to `:playing` (consistent with every other source zone) so `on_skip: :leave` cannot strand an unplayable card in `:playing`.

---

## 3. Intentional Rulings to Document (Keep As-Is)

Record these confirmed design decisions in `docs/port/catalog/README.md`:
1. **Zero-hit declared Attacks consume Weak / Vulnerable** (`hits.ex:17,189-216`, `hits_test.exs:108-138`): Kept as-is under a literal reading of p. 24.
2. **Enemy Strength cap is 8** (`status.ex:5`, `actor.ex:130`, `status_test.exs:6-34`): Kept as-is matching p. 24 `"Strength (Max 8)"`.
3. **Miracle `:use_miracle` restricted to `:play` phase and legal at 6 Energy** (`combat.ex:318-321,493-507`, `miracles_test.exs:131-159`): Kept as-is.
