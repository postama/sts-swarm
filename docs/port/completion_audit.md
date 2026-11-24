# Remaining non-Defect port audit

**The goal is incomplete.** This audit preserves the frozen inventory and the user-approved scope exclusion;
it does not redefine completion as registry membership or passing tests.

## Inventory and verification

The reproducible [catalog audit](catalog_audit.json) currently accounts for:

| Item | Evidence | Result |
| --- | --- | --- |
| Frozen card keys | `python_inventory.json` | 578 |
| Excluded Defect card keys | Existing Python provenance classification; no Java files read by the audit | 124 |
| Excluded encounter-facing references | User-approved [scope exclusions](scope_exclusions.json) | 2 |
| Required non-Defect card keys | Frozen inventory minus Defect and approved references | 452 |
| Registered required keys | Current Elixir catalog | 452 |
| Missing required keys | Current scoped registry audit | None; rule questions below remain |
| Required associated Power keys | Recursive closure of source card definitions | 47 of 47 registered; registration alone does not establish behavior |
| Unclassified frozen card keys | Audit output | None |
| Metadata comparisons | All 452 registered required definitions | Four intentional differences: Tantrum destinations and Parasite zero-cost/non-X metadata; behavioral checks cover the corrections |
| Development exchange schema | `Spire.Codec`, `codec_test.exs`, [exchange contract](serialization.md) | One fixed version 1 across all ten envelope kinds and nested envelopes |

The last full Elixir run after the closeout fixes passed 1,096 tests;
`mix format --check-formatted` passed. Source-generator/audit checks use
`uv run pytest -q` (4,213 passed); counts and fixture parity are supporting evidence, not a
claim of independently verified printed numbers or learned understanding.
Per-entity sources, behavior checks and remaining qualifications belong in the
single [catalog summary](catalog/README.md).

## Open ruling questions

These questions have already been raised. Their current behavior is explicit;
none has been silently promoted to a verified official rule.

| Issue | Current implementation or boundary | Needed resolution |
| --- | --- | --- |
| Exhausting virtual card copies | Python's transient copy disappears without ordinary Exhaust cleanup, so an Exhaust destination alone does not trigger Feel No Pain. Native copies retain that qualified convention. | Whether such a virtual Exhaust copy should produce an Exhaust event. [Details](card_copies.md) |
| Competing double/triple multipliers | One grant applies to an original; others wait. The native selector retains Python's larger-multiplier-first convention. | Which grant takes priority when the written one-multiplier rule permits more than one candidate. [Details](card_replays.md) |
| Corpse Explosion attached to a Boss | Its single physical attachment is implemented. Marked-Boss damage currently uses Python's nominal stored row; ordinary marked enemies and a neighboring Boss are tested separately. | Whether the marked Boss's death affects all rows or one selected row. [Details](card_attachments.md) |
| Copied Shiv damage modifiers | Real Shiv uses enter nonphysical history. The recorded base damage provisionally includes the original token-specific Accuracy/per-use bonus, matching Python; copies use the copying player's live ordinary modifiers. | Whether to retain that boosted base or start from one damage and apply copying-player token modifiers. [Details](card_history.md) |
| Copied Shiv card identity | The original token remains a non-card Attack. Python's copied surrogate follows the transient card-copy lifecycle and increments card counters; native copying retains that qualified convention. | Whether the copied token should remain a non-card Attack for card-play facts/counters. [Details](card_history.md) |

The card-count question concerns card-play facts/counters. Board-game After
Image reacts to discards and is not an example of a card-play trigger.

## Clarifications already applied

- Daze gains take all available copies up to the requested count, ignore the
  shortfall and continue resolving the card.

- Shield/Spear facing reference options are explicitly excluded from this goal
  and will be handled with the later Monster/encounter port.

- Feed's Strength reward applies to summoned enemies.
- Copied Corpse Explosion plays share the attachment tied to its one physical card.
- Corpse Explosion remains attached after an Omniscience play, overriding forced Exhaust.
- Doppelganger uses the copying player's current own-card cost rules: Blood for
  Blood uses the Silent's HP-loss state. This is not still an open printed-cost
  policy question.

## Other preserved limitations

The [Python gameplay-gap record](../../spire_rl/game/content/board_game/known_gameplay_gaps.json)
and catalog table distinguish existing unsupported behavior from newly ported
mechanics. Examples still qualified in the notes include Bullet Time's returned
card memory, some remaining multiplayer targets/Foreign Influence's other-player
branch, optional Swift Strike row swapping, Uppercut's argument provenance,
active-Power fallback/decline, Miracle surplus/timing, Status variant mapping and
nested Ethereal reaction ordering. These have not been made into additional
requirements for excluded systems or claimed as freshly verified printed rules.
See [cost grants](card_cost_grants.md), [active Powers](active_powers.md),
[Miracles](miracles.md), [Status destinations](exhaust_destinations.md) and
[reaction ordering](reactions.md).

## Goal 1 closeout review

The closeout fixes intentionally differ from raw Python where noted. Imported
English power descriptions interpolate the displayed draw/Block amount, while
Study and Distraction cards each apply two stacks. Native Study now draws the
captured stack count in Calm, and Distraction grants that count as Block once
per turn. Two physical copies therefore provide four, rather than silently
retaining two. Python fixtures still preserve their fixed-two results; native
stacked-copy tests cover the correction. Fresh physical-card verification of
these stacking interpretations remains pending; no one-copy cap was inferred.
Dexterity has no artificial 999-stack ceiling. Parasite remains unplayable but
has a literal zero-Energy cost, consistent with other native Curses; Python's
negative cost sentinel is retained in the source fixture, not treated as X.
Fire Breathing rechecks living enemies when a queued ability resolves, avoiding
a stale enemy-row choice after all enemies die.

The following review findings are explicitly qualified, rather than treated as
resolved printed rules:

| Finding | Decision and remaining boundary |
| --- | --- |
| Omniscience can select Reflex/Tactician | Keep current search eligibility. Imported `DefaultMod-Card-Strings.json` says Attack or Skill, without excluding unplayable Skills; `CardFilter.replay_eligible/0` intentionally describes repeat eligibility rather than play permission. `Autoplay` checks playability separately: a selected unplayable Skill is skipped and discarded by `on_skip: :discard`, then the draw pile is shuffled. This is a retained source-qualified convention, not independently verified official permission to select or discard such a card. An official ruling on this search/failed-play interaction is still needed; do not silently add a playable filter. |
| Double Tap `replayable: false` | Retain the Python flag for both variants pending written clarification. Imported upgrade text explicitly labels its cannot-be-played-twice sentence `(DEPRECATED)`; that sentence alone is insufficient authority for the restriction. Current tests verify this compatibility convention, not an official prohibition. Whether Omniscience/Burst may multiply Double Tap remains unresolved. |
| Multiple physical active Powers | Combust, Battle Hymn and Mayhem merge copies into a stack-scaled ability with one shared once-per-turn slot. They cannot activate copies independently, select separate targets between copies, or use a newly played second copy after the slot was spent. This is a known gameplay limitation, not verified physical-copy equivalence. See [active Powers](active_powers.md). |
| Vault discard order | `order_by: :energy_desc` preserves the Python automatic ordering convention for non-Retain discards. It does not implement a player's chosen discard order. Goal 2 must address ordered multi-card discards before validating top-discard interactions such as Claw, Scrape and Steam Barrier. No Defect behavior is added in this closeout. |

Focused additional checks cover Barricade retaining Block without preventing
HP loss or Shame's explicit Block loss, and full `Combat.preview/2` chance
boundaries for Mayhem and Havoc with waiting Double Tap/Burst grants.
The optional `Power.card_block_bonus` / `Power.card_bonuses` consolidation is
not performed here: it spans execution, mechanics and worker exchange, and
should be a separate shared-representation change with its own validation.
The observation projection, consequence features, caps and canonicalization
items explicitly assigned to Goal 6 remain deferred.

## Workflow and boundaries

Shared mechanics have separate commits; straightforward definition batches use
small logical groups. Current source fixtures extend parameterized generators
rather than adding per-card scripts. Routine provenance is in the summary table,
not individual entity documents. The single Codec development version is fixed
rather than incremented for each mechanic.

No new Defect/Orb, Potion, Relic, Monster, Run or training system is part of this
work. Standalone option bodies and permanent-deck card properties do not implement
their owning excluded lifecycles. The existing full `Combat` lifecycle remains
single-player; player-recipient choices operate in the card/state API without
claiming a full multiplayer encounter engine.
