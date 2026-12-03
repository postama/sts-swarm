# Elixir Simulator Review Fixes & Pre-Python-Deletion Checklist

Actionable findings from the independent read-only review of `elixir/` against the frozen Python reference (`spire_rl/`, `tests/`, and `docs/port/python_inventory.json`) and official **Slay the Spire: The Board Game Rulebook v2.30** (`docs/rules/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf`).

Baseline checks at review time:
- `cd elixir && mix test`: 1,620 passed (14.1s async)
- `cd elixir && mix format --check-formatted`: passed
- `uv run python -m scripts.port_inventory --check`: passed
- `elixir/` has **zero** runtime or test dependencies on `spire_rl/`, `scripts/`, or Python-only paths.

---

## 1. Before Deleting the Python Codebase

### 1.1 Confirmed Rulebook-Faithful Behaviors (Do NOT Revert to Python)
Verified directly against `docs/rules/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf`:
- **Sapphire Key (`elixir/lib/spire/run.ex:532-537`):** Elixir allows `:claim_sapphire` at `[:elite, :treasure]`. Rulebook v2.30 p. 22 confirms Sapphire Key is claimed by skipping a relic at an **Elite** or **Treasure** room. Python (`spire_rl/game/act_keys.py:20-27`) misread the Treasure chest icon as Merchant (`RoomKind.SHOP`). Keep Elixir's behavior and optionally note the correction in `docs/port/catalog/README.md`.
- **Quick Start Transform excluding Curses (`elixir/lib/spire/quick_start.ex:44,57`, `elixir/lib/spire/run_items.ex:614-616`):** Rulebook v2.30 pp. 7–8 explicitly states *"Curses can't be Transformed."* Keep Elixir's exclusion rather than Python's `include_purgeable_curses=True`.

### 1.2 Bug & Parity Divergences to Resolve or Document Before Deleting Python
1. **Defeated enemies remain legal `{:face_row, row}` targets** — *High*
   - **Where:** `elixir/lib/spire/combat.ex:1045-1050` vs `elixir/lib/spire/combat.ex:472-489`
   - **Issue:** `facing_moves/1` iterates over all `id <- combat.enemy_order` without filtering `combat.state.actors[id].hp > 0`, whereas `act(combat, {:face_row, row}, mode)` filters `hp > 0`. In Spire Shield & Spire Spear, once one enemy dies, the player can still face the dead enemy's row and dodge the surviving enemy's facing mechanic.
   - **Fix:** Filter `combat.state.actors[id].hp > 0` in `facing_moves/1` and add a focused regression test.

2. **`BGDeadAdventurer` die-control relic use carry-over into Elite combat** — *Medium*
   - **Where:** `elixir/lib/spire/run_items.ex:130-153` (compare `spire_rl/game/run.py:3630-3636`)
   - **Issue:** Python carries `used_event_die_relic_effects` into the resulting Elite combat (`initial_relic_uses`), whereas Elixir starts `combat_state/3` with empty `die_control_uses: %{}`. Rulebook v2.30 p. 19 ("Once per room"): *"Once used, flip the item over. Flip it face up after combat or when the party is done with the Event."*
   - **Fix:** Either carry event-used once-per-room die-control relics into event-triggered combats, or explicitly document the intended ruling in `docs/port/catalog/README.md`.

3. **`BGMindBloom` `"awake"` reverses effect order** — *Medium*
   - **Where:** `elixir/lib/spire/content/board_game/events/encounters.ex:34` (compare `spire_rl/game/content/board_game/events/mind_bloom.py:19-22`)
   - **Issue:** Elixir runs `[rule(:upgrade_cards, 2), rule(:lose_hp, 3)]`, prompting a player at `<= 3 HP` to pick 2 upgrades before dying, whereas Python applies `LOSE_HP(3)` first.
   - **Fix:** Check printed `BGMindBloom` card text; if HP loss precedes upgrades, swap the order and add a ≤ 3 HP test, otherwise document the order.

4. **Inconsistent Exordium `first_floor_skip` check** — *Medium*
   - **Where:** `elixir/lib/spire/run.ex:978-986` (compare `spire_rl/game/run.py:2970-2972`)
   - **Issue:** `skip_first_event?/2` checks `run.floor == 2` for `BGDeadAdventurer` (`first_skip_option != nil`), but checks "no prior `:event` room in `run.maps_revealed`" for `BGHallwayEncounter` / `BGMerchantEncounter` (`first_skip_option == nil`). Python checks `region == EXORDIUM and floor_number == 2` for all three.
   - **Fix:** Align all three to the intended board-game condition and document any intentional divergence from Python.

5. **Daily `:specialized` without `:sealed_deck` discards the 5 copies** — *Medium*
   - **Where:** `elixir/lib/spire/daily.ex:82-93`, `elixir/lib/spire/run.ex:544`
   - **Issue:** `specialized/4` only calls `RunItems.obtain_card/2` when `:sealed_deck in modifiers`; otherwise `:finish_daily_preview` clears `specialized: []` without adding the 5 copies to the deck. Matches a Python quirk (`spire_rl/game/run.py:2051-2057`), but is undocumented.
   - **Fix:** Either add the 5 copies to the deck when `:specialized` is active without `:sealed_deck`, or document the behavior explicitly.

### 1.3 Deletion Safety & Doc Updates
- **Verify board-game assets before deleting `spire_rl/`:** Confirm `assets/board_game_mod/` matches `spire_rl/assets/board_game_mod/` (`diff -rq assets/board_game_mod spire_rl/assets/board_game_mod`).
- **Keep `docs/port/` provenance & gap records:** `known_gameplay_gaps.json`, `provenance/`, `python_inventory.json`, `scope_audit.json`, `scope_exclusions.json`, `catalog/README.md`, `serialization.md`, `replay.md`.
- **Safe to delete:** `spire_rl/`, `tests/`, `scripts/`, `pyproject.toml`, `uv.lock` (and optionally `elixir/scripts/port_registry.exs`).
- **Doc updates:**
  - `docs/port/catalog/README.md:826-828`: Remove or qualify the live `python -m scripts.port_run_fixtures --check` command as historical.
  - `docs/port/README.md:134-161`: Optionally note pinned Git revision `6f3d9ce0` in the "Historical Python verification" section.
  - `PROJECT_SPEC.md:96-97` and `ELIXIR_PORT_GOAL.md`: Optionally update port phrasing to reflect completed migration.

---

## 2. Elixir Engine Bugs (Fix Before Model Training)

### High Priority
1. **`BGEnchiridion` crashes (`ArgumentError`) under `:prismatic_shard` Daily Climb**
   - **Where:** `elixir/lib/spire/content/board_game/relics/enchiridion.ex:9`, `elixir/lib/spire/run_items.ex:794-804`
   - **Issue:** `BGEnchiridion` triggers a 5-card `:rare_offer`, but `apply_rule/2` raises `ArgumentError, "Prismatic Shard requires a three-card rare offer"` when `size != 3`. Claiming `BGEnchiridion` from a boss chest or Heirloom in a `:prismatic_shard` run crashes on a legal action.
   - **Fix:** Define and implement a non-crashing resolution (e.g., fall back to normal single-character rare offer or cap mixed character decks at 4 + 1) and add a test.

2. **`Power.card_play_blocked?/2` ignores `PowerRestriction.exempt_tags`**
   - **Where:** `elixir/lib/spire/power.ex:608-612`, `elixir/lib/spire/card_play.ex:25-33`, `elixir/lib/spire/autoplay.ex:127-128`, `elixir/lib/spire/card_copy.ex:197-198` (contrast `elixir/lib/spire/power_change.ex:204-212`)
   - **Issue:** Once a `card_play_budget` hits `0`, `card_play_blocked?/2` blocks all cards—including cards whose tags are in `exempt_tags`.
   - **Fix:** Pass `card` (or `tags`) into `Power.card_play_blocked?/3` and check `not PowerRestriction.exempt?(entry.definition.restriction, card)`.

3. **`CardEconomy.playable_cost/5` omits `:source_card` binding and `CardCost.bind_play/2`**
   - **Where:** `elixir/lib/spire/card_economy.ex:125-132` (contrast `elixir/lib/spire/card_cost.ex:111-119`, `elixir/lib/spire/card_play.ex:36-39`)
   - **Issue:** Evaluating any card whose cost references `Quantity.played_card(...)` or `CardRef.relative(:source)` through `CardEconomy` will crash with `FunctionClauseError`/`KeyError`.
   - **Fix:** Bind `:source_card` and call `CardCost.bind_play/2` consistently with `CardPlay`.

4. **Stale/missing `state.enemy_intents` inside `Program.run` after `Summon` or `Effect.reroll_enemy_die`**
   - **Where:** `elixir/lib/spire/summon.ex:84-134`, `elixir/lib/spire/resolver.ex:323-340`, `elixir/lib/spire/combat.ex:587,1129-1180`, `elixir/lib/spire/enemy_intent.ex:32-46`
   - **Issue:** `Summon.resolve/3` adds actors without populating `state.enemy_intents`, and `reroll_enemy_die` updates `state.die.face` without refreshing intents until `Combat.settle/3`. Any mid-sequence rule calling `EnemyIntent.hit_count/2` (`Map.fetch!`) after a summon crashes with `KeyError` (or reads stale pre-reroll intents).
   - **Fix:** Sync `state.enemy_intents` immediately on summon insertion and die reroll.

### Medium Priority
5. **`:won` phase cannot resolve `pending_choice` or `reactions` from `:outside_combat` potions**
   - **Where:** `elixir/lib/spire/combat.ex:264-273, 592-593`
   - **Issue:** `legal_actions/1` checks `:won` before `pending_choice`/`reactions.pending`, and `settle/3` returns early on `:won`. Any `:outside_combat` potion that queues a reaction or choice during `:won` leaves it stuck (and a second `:use_potion` crashes in `Program.run/3`).

6. **`RunItemHandoff` does not suspend `Program.execute_sequence/4` or `Combat.settle/3`**
   - **Where:** `elixir/lib/spire/program.ex:804-807, 1217-1234`, `elixir/lib/spire/combat.ex:591-632`
   - **Issue:** `run_item_request` does not pause sequence execution or `settle/3` (currently masked only because `:courier` is standalone in `:play`).

7. **`CardCost.order_copies/4` ignores `CardPlayRule.cost`, `free_grants`, and omits `catalog`**
   - **Where:** `elixir/lib/spire/card_cost.ex:101-123` (contrast `card_cost.ex:46-55`)
   - **Issue:** Uses `discounted/4` instead of `effective/5` and calls 2-arity `Quantity.evaluate(cost, state)` without `catalog`.

8. **Enemy powers with `:end_turn`, `:next_turn`, or `:after_reset` durations never expire**
   - **Where:** `elixir/lib/spire/power_change.ex:84-87`, `elixir/lib/spire/combat.ex:622-625, 755, 764`
   - **Issue:** `Combat` only expires those durations for `combat.player`.

9. **Queued `:orb_passive` reactions do not verify the Orb is still held at resolution time**
   - **Where:** `elixir/lib/spire/orbs.ex:45-53, 212-214`
   - **Issue:** If another `:turn_end` reaction evokes/removes an orb before its queued `:orb_passive` resolves, the passive still fires.

10. **`end_protected` cards drawn during `:discard` lose `retained` status even if `retain: true`**
    - **Where:** `elixir/lib/spire/combat.ex:895-907`
    - **Issue:** Line 898 excludes `combat.end_protected` from `zones.retained`, stripping `retained_last_turn` credit from `retain: true` cards drawn via Ethereal-exhaust reactions (e.g., Dark Embrace).

11. **`HpLossCap.apply/4` ignores a tighter cap when `hp_loss_cap_remaining` is already set**
    - **Where:** `elixir/lib/spire/hp_loss_cap.ex:18-33`
    - **Issue:** Returns `state` unchanged whenever `hp_loss_cap_remaining != nil`, ignoring a tighter cap if two coexist.

12. **`Run.apply_ascension_start/1` unconditionally overwrites starting `hp`**
    - **Where:** `elixir/lib/spire/run.ex:1058-1059`
    - **Issue:** Overwrites `actor.hp` with `max_hp` (or `max_hp - 1` at A9+), silently healing any explicit `hp < max_hp` passed into `Run.new/3`.

13. **Asymmetric post-combat potion timing before `:terminal` Daily HP loss**
    - **Where:** `elixir/lib/spire/run.ex:233-235`, `elixir/lib/spire/combat.ex:264-266`
    - **Issue:** Out-of-combat potions in `:won` (e.g., `BGBloodPotion`) are only exposed when `PotionInventory.offers` is non-empty, so a 1-HP player can drink `BGBloodPotion` before `:terminal` only when a potion offer is pending.

14. **`DieControl.use/5` in `:preview` mode mutates `die_control_uses` without clearing `die.pending`**
    - **Where:** `elixir/lib/spire/die_control.ex:59-68`

---

## 3. Model Representation, Visibility & Codec Fixes (Fix Before Model Training)

1. **`HpLossGuard.remaining` mislabeled as `:hp` instead of `:count`** — *Medium*
   - **Where:** `elixir/lib/spire/model_observation.ex:302-308` vs `elixir/lib/spire/hp_loss_guard.ex:9,32,47,71`
   - **Fix:** Change `literal(:hp, amount)` to `literal(:count, amount)`.

2. **Set-order invariance broken by multi-card choice actions in `legal_actions`** — *Medium*
   - **Where:** `elixir/lib/spire/model_observation.ex:106-128, 375, 418-422`, `elixir/lib/spire/choices.ex:142-149`, `elixir/lib/spire/run_items.ex:456-459`
   - **Issue:** When `maximum >= 2`, `{:choose_cards, [c1, c2]}` and `{:choose_run_cards, [c1, c2]}` inherit the internal list order of unordered zones (`hand`, `discard`, `exhaust`, `items.deck`). Permuting an unordered zone changes `legal_actions` in `ModelObservation.observe/1`.
   - **Fix:** Canonicalize card lists in multi-card choice actions (e.g., sorted by copy ID or wrapped/mapped in `ModelObservation` + `engine_action/2`) and add a permutation test.

3. **Unwrapped raw lists & minor schema inconsistencies** — *Low*
   - Wrap raw lists in `ModelObservation`: `enemy_definition.ex:27` (`traits`), `summon.ex:49-57` (`roster`), and `power.ex:349-366, 404-408`.
   - `model_observation.ex:150-156` (`project_offer/1`): align `RunItems` offer counts (`minimum`, `maximum`, `packs`, `size`) with `literal(:count, ...)` used in `project_choice/1`.
   - `model_observation.ex:199-204` (`relic_mechanics/2`): handle custom/renamed unowned relics in `:equip` event rules instead of silently projecting to `nil`.
   - `consequence.ex:92, 234`: align raw `MapSet`s (`keys_gained`, `boundary.allocation.targets`) with the wrapped collection convention.
   - `codec.ex:3403-3415` (`worker_data/1`): watch out for recursive key-preservation silently dropping `.key` if future structs rename child fields in `mechanics/1` or nest structs inside tuples/maps.

### Missing Invariant & Round-Trip Tests to Add
- Set-order invariance in `ModelObservation.observe/1` during multi-card `{:choose_cards, ...}` and `{:choose_run_cards, ...}` and when permuting `items.deck` in `Run`.
- Run-level rename invariance (`option.key`, `stage`/`next_stage`) and `ModelObservation.engine_action/2` round-trips for `{:event, slot}`, `{:event, slot, {:relic, slot}}`, `{:neow, slot}`, `{:activate_relic, slot}`, `{:ignore_path, slot, room}`, `{:combat_item, _}`, and `{:item, {:die_control, slot, value}}`.
- Hidden-information invariance in `ModelObservation` / `Consequence` for `PotionReward` (`potion_deck`), `Summon` (`summon_pools`/`hidden_roster`), `DrawBranch`/`DrawAndPlay` on hidden draw top, and `Run.preview/2` on `{:event, _}`, `{:shop, _}`, and `{:claim_reward, _}`.
- Populated `Codec` round-trip tests in `codec_test.exs` covering `card_attachments`, `hp_loss_guards`, `card_history`, `summons`, `regrowing`, `reaction_continuations`, `shop`, `draft`, and `event`.

---

## 4. Minor Polish & Dead Code Cleanup

- Remove unreachable `apply_effect/2` `:draw` clause in `elixir/lib/spire/resolver.ex:296-300`.
- Remove unused `Power.retains_on_reset?/3` in `elixir/lib/spire/power.ex:540-548`.
- Deduplicate `expire_after_end_turn/2` in `elixir/lib/spire/power_change.ex:281-295` and `select_tracks` in `elixir/lib/spire/combat.ex:854-857`.
- Remove dead `pending_curse: nil` serialization compatibility field in `elixir/lib/spire/codec.ex:799-808`.
- Remove constant leading `1` in `elixir/lib/spire/card_cost.ex:102-103`.
- Fix missing comma in error message at `elixir/lib/spire/potion.ex:33`.
- Clean up terminal `:lost` state fields (`reactions.pending`, `pending_choice`, `reaction_continuations`, `end_protected`, `ethereal_reactions`, `wrath_end_pending`) in `elixir/lib/spire/combat.ex:598-602` to match `:won`.
- Replace hardcoded `"BGShivSurrogate"` in `elixir/lib/spire/shivs.ex:226` with a neutral virtual token key (e.g., `"@shiv-token"`).
- Review whether unused `DiscardedHallwayEvent` / `DiscardedMerchantEvent` / `DiscardedOldCoin` inventory-marker relics should be kept or removed once Python parity is retired.
