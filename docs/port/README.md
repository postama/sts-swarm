# Elixir port verification

## Baseline and scope

`python_inventory.json` freezes the pre-port Python source, definition fields,
functions, tests, registered entity keys (including upgrades), and generated
Ascension encounter combinations. Source hashes include known gaps and curated
verification records. It includes prototype definitions, run helpers, and
mod-only behavior, not just the board-game registries. Inspect the listed source
and tests when decomposing an inventory item into port tasks. A symbol list or
passing Python test is not evidence of official-rule correctness.

Generate once with `uv run python -m scripts.port_inventory`; use `--check` to
detect drift. Do not regenerate the baseline to hide missing work. Track port
evidence separately in this directory. Existing catalog gaps stay visible in
`spire_rl/game/content/board_game/known_gameplay_gaps.json`.

The first supported player scope is Python's single player with multiple enemies
and row targeting. Existing multiplayer approximations remain gaps, not claims
of multiplayer support. Preserve implemented Ascension, Daily and Quick Start
variants in the inventory; classify mod-only branches separately from printed
board-game rules rather than deleting them or presenting them as official.

Rule baseline: official reprint rulebook v2.30, with later applicable official
errata/clarifications taking precedence when identified. Catalog card editions
and individual printed checks must be recorded when verified. Sources:

- [Official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
- Python starting revision `6f3d9ce0` (the frozen hashes identify exact content), plus `known_gameplay_gaps.json` and imported card text in `spire_rl/assets/board_game_mod`

Do not consult Java mod source files during the port; if Python is incomplete
or ambiguous and official written rules, errata, and imported card text do not
resolve a question, record and raise it as an unresolved ambiguity.

## Remaining completion requirements

The [completion audit](completion_audit.md) consolidates current inventory
counts, required checks, already-applied user clarifications and the remaining
rules questions. The goal remains incomplete while those rulings are open;
user-approved encounter-facing exclusions are recorded explicitly.

## Current non-Defect registry audit

`scripts.port_catalog_audit` compares an exported Elixir registry with the frozen
inventory. It reads Python modules and their existing provenance docstrings;
it never reads Java files. It includes base and upgrade keys and recursively
collects associated Power definitions. Unclassified frozen keys are reported,
not silently excluded. Exact-key mismatches require reviewing intentional
aliases. Registry membership does not establish behavior or printed verification.

Export the registry from the `elixir` directory:

```sh
mix run -e 'cards = Spire.Content.BoardGame.Cards.definitions(); File.write!("/tmp/spire-registry.json", :json.encode(%{cards: Enum.map(cards, & &1.key), definitions: Map.new(cards, fn card -> {card.key, :json.decode(Spire.Codec.encode_card(card))["payload"]} end), powers: Enum.map(Spire.Content.BoardGame.Powers.definitions(), & &1.key)}))'
```

Then run from the repository root:

```sh
uv run python -m scripts.port_catalog_audit --registry /tmp/spire-registry.json --output docs/port/catalog_audit.json
```

The user explicitly excluded the two Shield/Spear facing reference options until
Monster/encounter work. The frozen inventory is unchanged; these approved
[scope exclusions](scope_exclusions.json) are subtracted separately from Defect.
All **452 required card keys** are registered, with no missing scoped card or
associated Power keys. Snecko Eye's two
reference bodies are now registered using shared Draw/supply rules without
starting a Relic lifecycle.
There are no unclassified frozen card keys and no absent associated Power keys.
This is not a completion claim. The [user-clarified Daze shortage policy](card_supply.md),
[copy/attachment qualifications](card_history.md) and recorded source limitations
remain part of the audit.

An export containing `definitions` also audits source metadata for every
registered frozen non-Defect definition. It checks eight booleans, kind, Strike,
tags, character provenance, known source rarity, fixed/X printed cost, minimum
X, upgrade link, ordinary/Exhaust destinations and presence of six callback
categories. Callback presence and metadata parity do not prove the callback's
behavior, numeric rules, legal actions or multiplayer support.

The current extended audit covers 452 registered keys. Its 28 discovered rarity
mismatches were corrected in three small source-verified metadata batches
(eight character, ten Colorless/reference and ten Status/option definitions).
The remaining two field differences are intentional Tantrum destinations. Tantrum moves its own physical source to draw through card
text; its default discard cleanup is needed when immediate victory skips that
text. The source comparison retains that difference rather than erasing it.
The 384 actual Tantrum scenarios, Rushdown ordering and lethal-interruption tests
provide the behavioral evidence. Fresh printed-card verification and broader
behavioral coverage remain distinct from this metadata check.

## Checklist

- [x] Freeze Python inventory and identify source hierarchy.
- [ ] Typed expressions, conditions, effects, sequences, and repetition.
- [ ] Immutable state and reproducible RNG.
- [ ] Damage, Block, HP loss, healing, resource bounds and timing.
- [ ] Card zones, draws, shuffle, discard, Exhaust, and retention.
- [ ] Triggers, deferred resolution, powers, statuses, orbs and stances.
- [ ] Combat phases, legal actions, choices, copies, enemies and encounters.
- [x] Native solo run progression, physical decks, rewards, Merchant, the 41 inventoried Events and starting modifiers. [Evidence and open rules](catalog/README.md#solo-run-and-events).
- [ ] Every inventoried catalog entry and generated variant.
- [ ] Visible observations, model mechanics, and action consequences.
- [ ] Full replay parity, documented corrections, and worker reproducibility.

## Current evidence

These are base-operation ports, not completed catalog entries or full-game
coverage. Their individual notes record pending interactions.

| Component | Evidence and limits |
| --- | --- |
| RNG | [Exact Python draw/shuffle parity and independent tasks](rng.md) |
| Damage | [Typed damage, Block absorption, Python resource transitions](damage.md) |
| Reset retention | [Live Block preservation at turn reset, separate from gains and stacks](reset_retention.md) |
| Block gain | [Printed player cap and intentional Python correction](block.md) |
| Block removal | [Removal and composed clearing; phase scheduling pending](block_removal.md) |
| HP-loss budgets | [Total-loss limits, prior damage, healing, reapplication and next-turn expiry](hp_loss_budgets.md) |
| HP loss | [Block bypass and bounded actual loss](hp_loss.md) |
| Healing | [Bounded actual recovery; restrictions pending](heal.md) |
| Energy | [Gain, loss and affordable payment; cost modifiers pending](energy.md) |
| Runtime count products | [Unit-preserving numeric scaling without repeating effects](quantity_products.md) |
| Composition | [Ordered rules, conditions and repetition](composition.md) |
| End-turn conditions | [Live conditional abilities, chosen order, and Panache/Ethereal correction](end_turn_conditions.md) |
| Explicit reaction checkpoints | [Serialized continuations between separate ability steps and draw/discard pairs](reaction_checkpoints.md) |
| Reactions | [Deferred events, simultaneous choices, limits and bound quantities](reactions.md) |
| Trigger actor roles | [Recipient roles, conjunctive filters and matching-only use limits](reactions.md) |
| Event actor bindings | [Captured actors and hit recipients, live guards and nested trigger scope](event_targets.md) |
| Mandatory draw callbacks | [Immediate source-copy payments before the next draw and deferred abilities](draw_callbacks.md) |
| Draw event trait filters | [Captured kind/tag matching, eligibility and source-independent usage rules](draw_event_filters.md) |
| Draw | [Python draw/shuffle parity and conservative chance boundary](draw.md) |
| Exchange | [Versioned JSON for the current core, not full game state](serialization.md) |
| Targets | [Typed actor bindings through all rule structures](targets.md) |
| Printed branch choices | [Structured alternatives, nested decisions and parent lifecycle](printed_options.md) |
| Physical cost grants | [Held-copy waivers, current-hand snapshots and expiry](card_cost_grants.md) |
| Physical cost reductions | [Typed per-copy discounts, retained snapshots and Establishment timing](card_discounts.md) |
| Declared enemy hits | [Selected move queries, scoped iteration, Dark Shackles and Flame Barrier](enemy_intent_queries.md) |
| Carried Gold | [Typed combat input, threshold reads and Hand of Greed](carried_gold.md) |
| Defeat bonuses | [Actual-hit outcomes, atomic rewards and Feed's clarified Summon eligibility](defeat_bonuses.md) |
| Copy eligibility | [Copy/replay/history traits and actual Python predicate comparisons](copy_eligibility.md) |
| Free card copies | [Independent transient instances, targets, inherited inputs and resumable cleanup; Exhaust cleanup clarification pending](card_copies.md) |
| Multiplication grants | [One reserved source, copies before the original and delayed original targeting/modifiers](card_replays.md) |
| Card history and cost identity | [Immutable completed definitions and printed/effective costs; clarified copying-player cost policy](card_history.md) |
| Physical card attachments | [One physical marker shared by copied text, defeat abilities and discard cleanup](card_attachments.md) |
| Draw-pile search | [Unordered revealed contents, bounded filtered selection and separate top-order knowledge](draw_search.md) |
| Generated card definitions | [State-local instances, deterministic allocation and shared runtime lookup](card_instances.md) |
| Filtered card rules | [Cost waivers, start-time consumption and captured cleanup policies](card_play_rules.md) |
| Exhaust destinations | [Ordinary Exhaust versus returned Status/Daze copies and preserved abilities](exhaust_destinations.md) |
| Card play | [Base costs, legal plays, zones and terminal corrections](card_play.md) |
| X costs | [Explicit chosen payments, typed captured quantities and separate free-play context](x_costs.md) |
| Status resources | [Ordinary Strength, Weak and Vulnerable arithmetic](status.md) |
| Hit groups | [Attack-wide modifiers, token consumption and enemy corrections](hits.md) |
| Combat phases | [Fixed-intent turn cycles, discard choices and replay checkpoints](combat.md) |
| Shared die | [One roll per round, observable face and explicit chance boundary](die.md) |
| Enemy patterns | [Die actions, opening scripts, loops, jumps and intent timing](enemy_patterns.md) |
| Die controls | [Tentative changes, rerolls, usage commitment and lock timing](die_controls.md) |
| Retain | [Per-copy memory and compositional play-context snapshots](retain.md) |
| Temporary Retain | [Per-copy grants, discard expiry and explicit Ethereal source limitation](retain_grants.md) |
| Scry | [Bounded inspection, subset discard, known prefixes and hidden preview boundary](scry.md) |
| Before-draw timing | [Explicit exception window, reset, inspection and normal draw/roll order](before_draw.md) |
| Free card play | [Physical lifecycle, scoped body, nested choices and inner cleanup](autoplay.md) |
| Non-card Attacks | [Shared hits, Attack facts, nested completion and explicit non-card semantics](virtual_attacks.md) |
| Miracle tokens | [Capped storage, manual use, combined fixed/X payment and explicit surplus ambiguity](miracles.md) |
| Shiv tokens | [Capped storage, separate Attacks, immediate overflow choices and combat lifetime](shivs.md) |
| Scoped hit bonuses | [Shared hit kinds, token-only passive modifiers and ordinary modifier composition](shiv_bonuses.md) |
| Per-use Shiv bonuses | [Typed temporary damage and separate targeted token uses](shiv_use_bonuses.md) |
| Poison | [Shared thirty-token pool, persistent HP loss and selectable end-turn ability](poison.md) |
| Area Poison | [Row/Boss scope, shared token events and user-selected random scarcity convention](area_poison.md) |
| Active Powers | [Manual use, shared per-turn allowance, and qualified unused end-turn offers](active_powers.md) |
| Power replacement | [Explicit positive-application assignment versus addition and zero no-op](power_replacement.md) |
| Card-play budgets | [Typed remaining allowance, zero gates, reservation and free-play interaction](play_budgets.md) |
| Immediate Scry discard | [Ordered callback timing, public holding copies and nested/victory cleanup](scry_inline.md) |
| Card-play blocking Powers | [Owner-scoped gates and expiry after end-turn abilities](card_play_blocks.md) |
| Card upgrades | [Explicit metadata, upgrade trees and physical-copy mapping](card_upgrades.md) |
| Card counts | [Filtered public-zone counts and scoped numerical values](card_counts.md) |
| Die availability | [Explicit public guard before numerical face reads](die_guard.md) |
| Stances | [Neutral/Calm/Wrath transitions, shared hit bonus and end damage](stances.md) |
| Catalog | [Individually converted entries and source-verification status](catalog/README.md) |

Remaining major areas: remaining non-Defect cards/powers, Defect Orbs and
cards, Potions, Relics, Monsters/Encounters, Run systems/Events, full-scope
replays, and final audit. No training has started.

Follow the lightweight workflow in `ELIXIR_PORT_GOAL.md`: keep separate commits
for shared behaviors and complex entities (batching straightforward catalog
entities that reuse existing primitives), record routine catalog provenance in
`docs/port/catalog/README.md` without standalone per-entity essays, reuse
parameterized fixture generators, and keep `Spire.Codec` on a single
development schema version while core mechanics are actively ported. This
checklist is a navigation aid, not a replacement for the full inventory or the
completion criteria in `ELIXIR_PORT_GOAL.md`.

## Replay contract (version 1)

Use language-neutral JSON, with string keys and tagged objects. A replay stores:

- `schema_version`, definition/version digest, and source evidence;
- complete initial simulator state (test harness only), including explicit RNG
  streams and ordered physical card copies;
- ordered actions with explicit choices and, when coupling different RNG
  algorithms, explicit chance outcomes;
- expected legal actions before each decision, canonical resulting full state,
  and separately expected player-visible observation;
- expected consequence trace for actions whose consequence interface is ported;
- classification: Python parity, official-rule correction, or unresolved.

Do not equate Java seed parity with Python seed parity. Compare exact integer
RNG states and 53-bit random numerators when porting Python's SplitMix64. Compare
legal action collections canonically while preserving order within effects,
piles, actions, and observations where order has meaning. Omit display names
from mechanic representations; preserve stable physical-copy identity in state.
Full replay state is never a model observation.

Only claim a replay field is verified once executable comparisons cover it.
Primitive fixtures precede full combat replays; they do not establish full-game
parity. Every rule correction needs its own source and expected behavior.
