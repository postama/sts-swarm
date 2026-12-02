# Elixir Mechanics & Encoder-Readiness Design Review

Read-only design review of the ported Elixir core (`elixir/lib/spire/`) and board-game catalog (`elixir/lib/spire/content/board_game/`) against `PROJECT_SPEC.md`, prioritized by expected impact on sample efficiency and transfer learning.

---

## Priority Summary

| Priority | Area | Core Lever |
| :--- | :--- | :--- |
| **P0 (Highest)** | **Action-consequence features from `Combat.preview/2`** | Expose deterministic per-action consequences (effective damage, Block consumed, HP delta, lethal, Weak/Vulnerable consumed, queued reactions, stance/energy delta, chance-boundary stop) directly from the existing preview path. |
| **P0 (Highest)** | **Eliminate ID/key leakage & set-ordering artifacts** | Strip `:key` from `PowerChange.mechanics/1`, remove base64 power/copy IDs from `Reactions.observe_public/1`, and treat set-like collections (`hand`, `discard`, `exhaust`, `powers`, `pending` within a batch, `triggers`) as unordered sets rather than ID-sorted lists. |
| **P1 (High)** | **Unify fragmented primitives across cards & powers** | Merge `EnemyEffect` into `Effect`, replace `Program.snapshot_card_count/4` with a first-class `Quantity.card_count/3`, unify `Card` playability (`other_hand_filter`) and `on_scry_discard` with `Condition`/`Trigger`, and replace single-power boolean flags with compositional policies. |
| **P1 (High)** | **Canonicalize equivalent card/power encodings** | Standardize multi-hit encoding (`amounts` vs `count`), conditional bonus encoding (`Quantity.conditional` vs `Program.conditional`), counted-transfer patterns, single-card `ChooseCards` timing, and `Quantity.as`/`scale` ordering so identical mechanics produce identical token graphs. |
| **P2 (Medium)** | **Surface implicit engine rules in observation/rule schema** | Expose resource caps (Block 20, Energy 6, Strength 8, Weak/Vuln 3, Shivs 5), Weak+Vulnerable cancellation and once-per-hit-group consumption, Block expiration timing, and zero-stack budget persistence explicitly rather than hiding them in resolver code. |
| **P3 (Hygiene)** | **Numerical scale & sentinel consistency** | Remove magic sentinels (`99` in `StormOfSteel`/`Concentrate`, `999` in `LikeWater`), normalize typed `Quantity` vs raw integer fields in `Trigger`/`DieControl`/`PendingChoice`, and fix `Distraction`'s hardcoded literal `2`. |

---

## 1. Action-Consequence Opportunities (P0)

`PROJECT_SPEC.md` emphasizes exposing simulator-derived consequences of legal actions without leaking hidden state or RNG. The Elixir simulator already implements exact deterministic prefix execution that stops cleanly at `:requires_chance` (unknown draw beyond `known_top`, die roll, scarce Poison allocation) or `:requires_choice` (`ChooseCards`, `ChooseEnemy`, `Scry`, `Shivs` overflow) via:

- `elixir/lib/spire/program.ex:161-177` (`Program.preview_transition/3`)
- `elixir/lib/spire/card_play.ex:73-84` (`CardPlay.preview_transition/4`)
- `elixir/lib/spire/combat.ex:246-268` (`Combat.preview/2`)

### Deterministic consequences derivable directly from `Combat.preview(combat, action)`

For every legal action in `Combat.legal_actions/1` (`{:play, action}`, `{:use_shiv, target}`, `{:reaction, id}`, `:end_turn`), build a pure consequence aggregator over `{observation, trace, status}`:

1. **Per-target combat arithmetic** (`elixir/lib/spire/resolver.ex:39-172`, `elixir/lib/spire/hits.ex:96-108`):
   - `total_effective_damage`, `hit_count`, `block_consumed`, `hp_delta` (preserving distinction between blockable damage, block-bypassing `:lose_hp`, and `:heal`), `block_gained` (post-cap, surfacing wasted Block above 20), `target_defeated` (lethal flag), `combat_outcome` (`:won` / `:lost` / `:ongoing`).
   - `tokens_cleared` on enemy defeat (Strength/Weak/Vulnerable/Poison removed).
2. **Status & modifier economy** (`elixir/lib/spire/hits.ex:96-154`, `elixir/lib/spire/status.ex:28-38`):
   - `weak_consumed` (on player) and `vulnerable_consumed` (on target).
   - `status_deltas` (post-cap `change` for Strength/Weak/Vulnerable/Poison, distinguishing capped waste from actual gain) and `poison_pool_remaining` delta.
3. **Resource & stance deltas** (`elixir/lib/spire/resolver.ex:165-172`, `elixir/lib/spire/stance_change.ex:54-61`, `elixir/lib/spire/shivs.ex:117-124`):
   - Net `energy_delta` (cost spent + Calm exit energy + `gain_energy`, post-6-cap).
   - `stance_before` -> `stance_after`, `shivs_gained` vs `shiv_overflow_count`, `card_play_budget_delta` (Time Warp).
4. **Triggered reactions & boundary flags** (`observation.state.reactions.pending`, `status`):
   - Count and mechanics summary of newly queued reactions (Envenom, Feel No Pain, Dark Embrace, Mental Fortress, Rushdown, After Image) — deterministic before unknown draws.
   - Boundary flags: `stops_at_chance`, `blocked_effect_op` (`:draw`, `:scry`, `:roll_die`, scarce `:apply_poison`), `known_cards_drawn_count`, `unknown_cards_remaining_count`, `stops_at_choice` (with choice kind & bounds).
5. **End-turn preview (`:end_turn`)**:
   - Deterministic end-of-turn consequences up to the first choice/reaction/chance boundary: Wrath self-damage, Poison proc HP loss on all poisoned enemies (including whether Poison is lethal before enemy attacks), Ethereal exhausts, and—when intents are locked and no draw/choice intervenes—exact incoming enemy damage vs current Block (`net_hp_loss_if_end_turn`, `survives_enemy_turn`).

### Visibility & evaluation guardrails

- Never preview past `:requires_chance`. `Draw.preview_transition/2` (`elixir/lib/spire/draw.ex:14-30`) and `Scry.uncertain?/2` (`elixir/lib/spire/scry.ex:49-50`) already enforce `known_top`.
- Keep raw-mechanics features and preview-consequence features toggleable so supervised mechanics experiments can evaluate arithmetic learning independently (`PROJECT_SPEC.md`).

---

## 2. Over-Specialized or Duplicated Primitives (P1)

1. **Merge `EnemyEffect` into `Effect`**
   - `Program.hits/5` accepts either `[Target.t()]` or `%EnemySelection{}` (`elixir/lib/spire/program.ex:111-115`), whereas non-hit AoE effects use a separate `EnemyEffect` struct (`elixir/lib/spire/enemy_effect.ex:1-63`), used only by `crippling_cloud.ex`, `indignation.ex`, and `powers/noxious_fumes_area.ex`.
   - `Indignation` vs `Indignation+` (`indignation.ex:24-32`) and `NoxiousFumes` vs `NoxiousFumesArea` (`noxious_fumes.ex` vs `noxious_fumes_area.ex`) serialize as different op trees (`:apply_vulnerable` / `:apply_poison` vs `:enemy_effect`) even though only target scope changed.
   - **Action:** Allow `Effect.target` to accept `%EnemySelection{}` and retire `EnemyEffect`.

2. **Replace `Program.snapshot_card_count/4` with `Quantity.card_count(owner, zone, filter)`**
   - Unfiltered hand count uses `Quantity.resource(own, :hand_count)` (`mind_blast.ex`, `expertise.ex`, `spirit_shield.ex`), while filtered hand count requires `Program.snapshot_card_count/4` + `Quantity.saved(:count)` (`flechettes.ex`, `impatience.ex`, `rage.ex`, `sands_of_time.ex`) even when the hand is not mutated.
   - **Action:** Add `Quantity.card_count(owner, zone, filter)` and only wrap in `Program.snapshot/2` when the body mutates the zone before reading the count.

3. **Unify single-power boolean flags on `Power`** (`elixir/lib/spire/power.ex:5-14`)
   - Four flags exist for two powers: `blocks_card_play` and `expires_after_end_turn` (`Conclusion` only), and `card_play_budget` and `replace_stacks_on_apply` (`TimeWarp` only).
   - `blocks_card_play: true` is equivalent to `card_play_budget: true` at `0` stacks (`elixir/lib/spire/power.ex:114`).
   - Turn-scoped restrictions are split across `Power` (`Conclusion`), `DrawControl` (`battle_trance.ex:17`, `elixir/lib/spire/draw_control.ex`), and `Deferred` (`flex.ex:14-15`).
   - **Action:** Factor power policies into orthogonal typed fields: `stacking: :add | :replace`, `duration: :combat | :end_turn | :next_turn_reset`, and `restriction: nil | %{op: :card_play_budget, ...} | %{op: :block_draw}`.

4. **Unify one-off `Card` hooks (`other_hand_filter` and `on_scry_discard`)**
   - `other_hand_filter` (`elixir/lib/spire/card.ex:17`) is used only by `clash.ex:21` and `signature_move.ex:21`. With `Quantity.card_count/3`, both can use a general `play_condition`.
   - `on_scry_discard` (`elixir/lib/spire/card.ex:13`) + `Autoplay` (`elixir/lib/spire/autoplay.ex`) are used only by `weave.ex:24-25`, while `reflex.ex`, `tactician.ex`, and `sentinel.ex` use `intrinsic: [Trigger.new(...)]`. Expressing `Weave` as an `intrinsic` trigger with an explicit timing mode (`:inline` vs `:queued`) avoids a separate card-level slot.

5. **Canonicalize duplicated card encodings**
   - **Multi-hit attacks:** `tantrum.ex:5` encodes `Tantrum+` as `amounts: [1, 1], count: 1`, whereas `twin_strike.ex`, `flying_sleeves.ex`, `dagger_spray.ex`, and `conclude.ex` encode equal hits as `amounts: [d], count: n`. Normalize uniform multi-hits to `amounts: [d], count: n`.
   - **Conditional bonus vs two effects:** `bane.ex` and `windmill_strike.ex` use `Quantity.add(..., Quantity.conditional(...))`, while `halt.ex`, `perseverance.ex`, and `blur.ex` emit two `Effect.gain_block` calls via `Program.conditional`. Preserve two calls only where rules require two `:block_gained` events; otherwise canonicalize to `Quantity.conditional`.
   - **Repeat-1-Block vs scaled single Block:** `rage.ex` and `spirit_shield.ex` use `Program.repeat(count, Effect.gain_block(own, 1))`, whereas `second_wind.ex` uses a single scaled `Effect.gain_block`. Verify rule equivalence and unify if identical.
   - **Counting moved cards:** `storm_of_steel.ex` and `concentrate.ex` use `ChooseCards` `after_selection:` + `Quantity.selection_count()`, whereas `second_wind.ex` uses `Program.snapshot(:hand_count)` + `Quantity.subtract(saved, :hand_count)`. Unify on a shared moved-count binding across `ChooseCards` and `transfer_all`.
   - **`ChooseCards` `timing: :simultaneous` on `min=1, max=1`:** Present on `acrobatics.ex`, `dagger_throw.ex`, `prepared.ex` (base), `sever_soul.ex` (base); omitted on `survivor.ex`, `burning_pact.ex`, `true_grit.ex`, `headbutt.ex`, `warcry.ex`, `rampage.ex`, `exhume.ex`. Canonicalize `max == 1` to one timing value.
   - **`HitBonus` `:shiv_token` specialization:** `accuracy.ex:9` and `elixir/lib/spire/power.ex:127,134-135` hardcode `:shiv_token`. Generalizing to a tag/predicate matcher prepares for Strike-specific or 0-cost bonuses.

---

## 3. Missing Structural Distinctions & Implicit Rules (P2)

1. **Hardcoded resource caps are absent from definitions/observations**
   - Player Block `20` (`elixir/lib/spire/resolver.ex:69`, `actor.ex:39`), Energy `6` (`resolver.ex:156`, `actor.ex:40`), Strength `8` / Weak `3` / Vulnerable `3` (`status.ex:5-12`).
   - Unlike `Poison.rules/0` (`capacity: 30`, `poison.ex:17-24`) and `Shivs.mechanics/1` (`capacity: 5`, `shivs.ex:66`), these caps are not surfaced in `State.observe/1`.
   - **Action:** Expose resource caps (and/or headroom `cap - value`) in state observation.

2. **Hit-group arithmetic & status consumption hidden in `Hits`** (`elixir/lib/spire/hits.ex:35-39,56-62,121-154`)
   - Additive bonuses (`strength + stance_bonus + power_bonus`) apply before Weak/Vulnerable.
   - Weak (`-1`, floor `0`) and Vulnerable (`x2`) **cancel each other** (`modified(damage, true, true) -> damage`).
   - Weak and Vulnerable are checked on entry and consumed **once per hit group** (including zero-hit declared attacks on living targets).
   - **Action:** Surface effective per-hit modifier state in observation and exact resolved values in preview consequences.

3. **Block expiration & turn-lifecycle rules hidden in `Combat`**
   - Player Block resets at `:start_turn` (`combat.ex:480`); enemy Block resets at `:enemy_reset` (`combat.ex:619-626`); Wrath end-turn damage fires after end-turn reactions and before discard (`combat.ex:421-422`); `end_protected` Ethereal-drawn cards skip discard (`combat.ex:726-772`).
   - **Action:** Represent per-hand-card flags (`retained`, `retain_granted`, `end_protected`) on card observations rather than separate ID lists.

4. **Time Warp budget rules hardcoded in engine** (`elixir/lib/spire/power_change.ex:71-97`, `power.ex:117-124`)
   - `:shiv in card.tags` exemption and `budget_mechanics/0` are hardcoded in code rather than data on the `Power` struct; zero-stack persistence is special-cased for `card_play_budget` (`power_change.ex:52-55`).

5. **Reaction queue semantics hidden in `Reactions`**
   - `turn_uses`, `combat_uses`, and `one_shots` are consumed at **queue time** (`reactions.ex:84-95`) even if `resolution_condition` later skips resolution.
   - `CombatStats` and `TurnStats` update for the entire simultaneous `record_window/2` before evaluating any trigger in that window (`reactions.ex:57-62`).
   - Power `turn_uses`/`combat_uses` are not cleared on power removal/re-application (`power_change.ex:112-129`).
   - `living_enemy_count > 0` is duplicated in `DarkEmbrace`, `InfiniteBlades`, `NoxiousFumes`, `NoxiousFumesArea` (both `condition` and `resolution_condition`), but omitted in `Rushdown` and `Foresight`. Make this consistent.

---

## 4. Encoder-Readiness Pitfalls (P0 & P3)

### A. ID / Name Leakage (P0 — violates `PROJECT_SPEC.md` rename invariance)

1. **`PowerChange.mechanics/1` injects `:key`:**
   - `elixir/lib/spire/power_change.ex:25` (`power: Map.put(Power.mechanics(change.power), :key, change.power.key)`) and `:88` (`consume_card_play/3`).
   - Because `Card.mechanics/1` traverses `Program.mechanics/1` -> `PowerChange.mechanics/1`, every Power-applying card leaks the Power's string key into its mechanics representation.
   - **Fix:** Remove `:key` from `PowerChange.mechanics/1`; keep `:key` strictly in `Codec` serialization (matching `Card.mechanics/1` vs `Codec.card_data/1`).
2. **Base64-encoded `power.key` and `copy` IDs in `Reactions.observe_public/1`:**
   - `power_change.ex:155-160` (`"@power/<b64(owner)>/<b64(key)>/<index>"`) and `card_abilities.ex:65-69` (`"@intrinsic/<b64(owner)>/<b64(copy)>/<index>"`) appear verbatim in `Reactions.observe_public/1` (`reactions.ex:158-202`) along with internal sequence counters (`next_id`, `next_batch`, `next_schedule`).
   - **Fix:** Strip internal trigger IDs and monotonic counters from model-facing observations; represent triggers/pending reactions by their structured mechanics and joinable entity references only.
3. **Map keys in `State.observe/1` & `Combat.observe/1`:**
   - Actor IDs, copy IDs, and power keys must be used only as relational/attention join keys in the encoder adapter, never embedded as tokens.

### B. Ordering Artifacts on Sets (P0)

- **Unordered zones stored as lists** (`elixir/lib/spire/zones.ex:71-85`): `hand`, `discard`, `exhaust`, `powers`, `retained`, `retain_grants` are sets — do not attach positional embeddings. Reserve positional encoding strictly for `known_top`, `Program.sequence`, `EnemyPattern.script`, and `enemy_order`.
- **Lexicographical string sorting on trigger/power IDs:**
  - `reactions.ex:69` (`Enum.sort(state.reactions.triggers)`) sorts `"@scheduled/10"` before `"@scheduled/2"` and sorts power triggers by base64 of `owner`/`key`. Within a simultaneous `batch`, `pending` is a set (no positional encoding).
  - `power_change.ex:77,142` sorts powers by `power.key`.
- **`EnemyMove.faces`** (`elixir/lib/spire/enemy_move.ex:8`): Unsorted list; encode as a 6-bit indicator vector / probability `length(faces) / 6`.
- **`ChooseCards` `order_by: :energy_desc`** (`storm_of_steel.ex:22`, `concentrate.ex:22`): Verify whether it has any observable gameplay impact under `timing: :simultaneous` or is purely a Python-parity artifact.

### C. Inconsistent Numerical Units, Scales, and Sentinels (P3)

1. **Magic sentinels:**
   - `storm_of_steel.ex:19` and `concentrate.ex:19` use `Quantity.literal(:count, 99)` for unbounded max selection instead of `Quantity.resource(own, :hand_count)` or `:unbounded`.
   - `powers/like_water.ex:18` sets `max_stacks: 999` while all other unbounded powers use `max_stacks: nil`.
2. **Hardcoded literal instead of stack scaling:**
   - `powers/distraction.ex:9` uses `Quantity.literal(:block, 2)` instead of `Quantity.as(:block, Quantity.power(:stacks))` and omits `max_stacks: 1`.
3. **Mixed `Quantity` vs raw integers in mechanics maps:**
   - `Power.mechanics/1` wraps `max_stacks`, `spend`, `minimum_to_play` as `Quantity.mechanics(...)` (`power.ex:101-121`), whereas `Trigger.mechanics/1` (`max_per_turn`, `max_per_combat`), `DieControl.mechanics/1` (`delta`, `max_uses`), `Choices.observe/1` (`minimum`, `maximum`), and `Quantity.scale/2` (`factor`) emit raw integers. Standardize onto one convention for the encoder.
4. **Inconsistent `Quantity.as/2` placement & boolean-as-count:**
   - `malaise.ex:9,16-17` adds in `:energy` then casts; `skewer.ex` and `whirlwind.ex` cast `:x_energy` to `:count` then add. `second_wind.ex:11` casts before `scale`; `heavy_blade.ex:28-30` and `sands_of_time.ex:14` `scale` before `as`. Standardize on operating in the source unit and casting at the consuming `Effect` boundary.
   - `Quantity.played_card(:retained_last_turn)` (`quantity.ex:105`) is a boolean encoded as `:count > 0` (`outmaneuver.ex`, `perseverance.ex`, `windmill_strike.ex`). Prefer a `Condition.played_card_retained/0` predicate.
5. **Unit-specific normalization ranges for the Elixir encoder:**
   - `:energy` (`0..6`), `:weak` / `:vulnerable` (`0..3`), `:strength` (`0..8`), `:die_face` (`1..6`), `:block` (`0..20` player, uncapped enemy), `:poison` (`0..30` shared pool), `:count` (`0..10` once `99`/`999` sentinels are removed), `:damage` / `:hp` (`0..50+`).

---

## Implementation Checklist

The sections above record the original review. This checklist reflects the current implementation.

- [x] **P0 — Strip `:key` from `PowerChange.mechanics/1`.** The Power tests cover renaming a Power nested in a change and in a Card.
- [x] **P0 — Clean model-facing reaction observations.** `ModelObservation` omits internal trigger IDs and counters and marks ordered and unordered collections explicitly.
- [x] **P0 — Implement `Consequence` over `Combat.preview/2`.** Tests cover deterministic action consequences and stopping at choice and chance boundaries, including draws beyond `known_top`.
- [x] **P1 — Consolidate enemy effects and card counts.** `Effect` handles enemy selections, `Quantity.card_count/3` replaces `Program.snapshot_card_count/4`, and `Card.play_condition` replaces `other_hand_filter`.
- [x] **P1 — Factor `Power` policies.** Conclusion and Time Warp use typed duration, stacking, and restriction fields.
- [x] **P1 — Canonicalize `Tantrum+` hits.** `ModelObservation.mechanics/1` also normalizes single-card choice timing, cast/scale order, and the retained-card predicate in model input.
- [x] **P2 — Surface resource caps and per-hand-card flags.** The model projection exposes these for state and combat observations.
- [x] **P3 — Remove `99`/`999` sentinels and fix `Distraction` stack scaling.** Model observations also normalize trigger and die-control limits, choice bounds, and arithmetic parameters into typed quantities.
- [ ] **P1 — Unify draw restrictions with Power policies.** Battle Trance still uses `DrawControl`.
- [ ] **P1 — Share a moved-card count binding across selection and bulk transfer.** Second Wind still computes the count from a hand-size snapshot.
