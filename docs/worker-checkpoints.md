# Frozen worker exchange schema v1

`Spire.Codec.schema_version/0` returns `1`. All public documents are JSON
objects with exactly `schema_version`, `kind` and `payload`. A nested document
carries its own kind and version. Case-sensitive enum atoms serialize as
strings. Nullable fields use JSON null. Collections use JSON arrays in
execution order where applicable. Identity maps use string keys.

```json
{"kind":"combat_action","payload":{"op":"end_turn"},"schema_version":1}
```

| Kind | Entry points | Payload |
| --- | --- | --- |
| `rule` | `encode_rule/1`, `decode_rule/1` | One typed effect, composite program or supported specialized rule. The `op` tag selects its field grammar. |
| `trigger` | `encode_trigger/1`, `decode_trigger/1` | Event, actor/card matching, bound rules, guards and usage limits. |
| `enemy_pattern` | `encode_enemy_pattern/1`, `decode_enemy_pattern/1` | Ordered script and die-move entries, loop pointer, start and intent mechanics. |
| `die_control` | `encode_die_control/1`, `decode_die_control/1` | Control mode, signed delta, use limit and condition. |
| `card` | `encode_card/1`, `decode_card/1` | Definition key, typed cost, rules, metadata, callbacks and inline upgrade. |
| `potion` | `encode_potion/1`, `decode_potion/1` | Identified potion definition and applicable effect, timing, pricing or life-saving fields. |
| `relic` | `encode_relic/1`, `decode_relic/1` | Identified relic definition with combat/run rules, charges and merchant terms. |
| `catalog` | `encode_catalog/1`, `decode_catalog/1` | Rule/card definitions and physical-copy-to-definition mapping. |
| `action` | `encode_action/1`, `decode_action/1` | Card-play payload with copy, target and X payment. |
| `combat_action` | `encode_combat_action/1`, `decode_combat_action/1` | Tagged decision. A play wraps an `action` envelope. |
| `run_item_action` | `encode_run_item_action/1`, `decode_run_item_action/1` | Tagged item-layer decision. Shared actions wrap a `combat_action` envelope. |
| `run_action` | `encode_run_action/1`, `decode_run_action/1` | Tagged scheduler decision, with nested action documents for combat and item decisions. |
| `state` | `encode_state/1`, `decode_state/1` | Actors, ordered physical zones, RNG, layout and resources, rules, continuations, histories and internal IDs. |
| `combat` | `encode_combat/1`, `decode_combat/1` | Nested `state` and `catalog`, combat scheduling, enemy tracks and encounter metadata. |
| `run_items` | `encode_run_items/1`, `decode_run_items/1` | Nested `state` and `catalog`, physical master deck, item inventory, reward decks and pending work. |
| `run` | `encode_run/1`, `decode_run/1` | Nested `run_items` and optional `combat`, maps, encounter pools, progression, reveals and run RNG. |

## Canonical encoding and compatibility

- Producers use the current field set and emit UTF-8 JSON with recursively
  sorted object keys and exact integers. Use an integer-safe parser for
  64-bit RNG states. Preserve array order, physical copy IDs and exact
  enum/operation tags through a decode and re-encode.
- `Spire.Codec` and the validated constructors define the full payload
  grammar. The [checked-in examples](../sim/crates/spire_core/tests/fixtures/codec_v1.json)
  freeze representative documents for all 16 kinds. Codec and worker replay
  tests cover typed payload fields, ordered state, exact version and document
  kind, and composed checkpoints through mid-action suspension. The decoder
  requires JSON integer `1`; strings, floats and other versions are rejected.
  Existing reader defaults for omitted historical fields retain their
  meanings. Those defaults do not establish compatibility with arbitrary
  development snapshots that also used version 1.
- Keep this writer shape and the meaning of existing fields stable. A change
  that alters valid v1 payloads or their semantics requires a new schema
  version, an explicit read or migration strategy, and updated goldens.
  Model projection can evolve independently of this worker contract.
- The current writer uses `enemy_layout.bosses`, a list of Boss actors.
  Readers migrate the prior singular `boss` value into that list. Run readers
  accept inert legacy fields in standard solo checkpoints and reject
  checkpoints from retired run modes, including runs saved with concealed
  map tokens enabled. Older rooms may omit `token_back`.
- Selected-hit continuations can carry accumulated per-target HP damage.
  Replay an earlier mid-Attack checkpoint from before the Attack if its
  already-dealt HP damage is needed.
- For reproducibility, retain the simulator revision along with the trusted
  starting checkpoint and ordered action documents. Compare exact
  re-encodings when checking a worker round trip on one revision. Separately
  record the cross-language chance coupling and intentional rule expectations
  used by the comparison fixtures.

Worker documents are private. They include actual concealed card and reward
order, RNG, continuation state and internal identifiers. The supported model
input is `Spire.ModelObservation`, with optional `Spire.Consequence` features.
The exchange contract is for trusted worker and replay harness use.

State checkpoints may include `enemy_die_intents`, the bound move bodies used
to refresh selected intents during an enemy die reroll. A combat checkpoint can
rebuild this lookup from its tracks and enemy patterns. A pending run item
handoff may include `suspended_frames`, the number of continuation frames held
until the run item resolves. Both fields default to empty or zero when decoding
earlier version 1 checkpoints. Older event payloads may include the retired
`pending_curse` field.
Encounter rewards include `card_reward: true` when they explicitly grant a
normal Card Reward. An omitted field defaults to false.
