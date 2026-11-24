# Remaining non-Defect port audit

**The goal is incomplete.** This audit preserves the requested frozen scope;
it does not redefine completion as registry membership or passing tests.

## Inventory and verification

The reproducible [catalog audit](catalog_audit.json) currently accounts for:

| Item | Evidence | Result |
| --- | --- | --- |
| Frozen card keys | `python_inventory.json` | 578 |
| Excluded Defect card keys | Existing Python provenance classification; no Java files read by the audit | 124 |
| Required non-Defect card keys | Frozen inventory minus Defect | 454 |
| Registered required keys | Current Elixir catalog | 452 |
| Missing required keys | Shield/Spear facing references below | 2; incomplete |
| Required associated Power keys | Recursive closure of source card definitions | 47 of 47 registered; registration alone does not establish behavior |
| Unclassified frozen card keys | Audit output | None |
| Metadata comparisons | All 452 registered required definitions | Two intentional Tantrum destination-field differences; text movement and victory cleanup have behavioral tests |
| Development exchange schema | `Spire.Codec`, `codec_test.exs`, [exchange contract](serialization.md) | One fixed version 1 across all ten envelope kinds and nested envelopes |

The last full Elixir run after schema consolidation passed 1,086 tests;
`mix format --check-formatted` passed. Source-generator/audit checks use
`uv run pytest -q`; counts and fixture parity are supporting evidence, not a
claim of independently verified printed numbers or learned understanding.
Per-entity sources, behavior checks and remaining qualifications belong in the
single [catalog summary](catalog/README.md).

## Open scope and ruling questions

These questions have already been raised. Their current behavior is explicit;
none has been silently promoted to a verified official rule.

| Issue | Current implementation or boundary | Needed resolution |
| --- | --- | --- |
| Shield/Spear facing reference options | `BGShieldSpear_Shield` and `BGShieldSpear_Spear` are unported. Python bodies select encounter-facing effects; their owning Monster/encounter system is explicitly excluded. No inert placeholder was registered to close the count. | Clarify treatment of these two inventoried references within the no-Monsters boundary. See the catalog rows. |
| Insufficient physical Daze supply | Available physical copies are acquired and reused. An insufficient pool raises an explicitly unresolved-rule error, before acquisition; no official failure, partial gain or play-legality policy is claimed. | Written or user clarification of an empty/insufficient ten-card Daze deck. [Details](card_supply.md) |
| Exhausting virtual card copies | Python's transient copy disappears without ordinary Exhaust cleanup, so an Exhaust destination alone does not trigger Feel No Pain. Native copies retain that qualified convention. | Whether such a virtual Exhaust copy should produce an Exhaust event. [Details](card_copies.md) |
| Competing double/triple multipliers | One grant applies to an original; others wait. The native selector retains Python's larger-multiplier-first convention. | Which grant takes priority when the written one-multiplier rule permits more than one candidate. [Details](card_replays.md) |
| Corpse Explosion attached to a Boss | Its single physical attachment is implemented. Marked-Boss damage currently uses Python's nominal stored row; ordinary marked enemies and a neighboring Boss are tested separately. | Whether the marked Boss's death affects all rows or one selected row. [Details](card_attachments.md) |
| Copied Shiv damage modifiers | Real Shiv uses enter nonphysical history. The recorded base damage provisionally includes the original token-specific Accuracy/per-use bonus, matching Python; copies use the copying player's live ordinary modifiers. | Whether to retain that boosted base or start from one damage and apply copying-player token modifiers. [Details](card_history.md) |
| Copied Shiv card identity | The original token remains a non-card Attack. Python's copied surrogate follows the transient card-copy lifecycle and increments card counters; native copying retains that qualified convention. | Whether the copied token should remain a non-card Attack for card-play facts/counters. [Details](card_history.md) |

The card-count question concerns card-play facts/counters. Board-game After
Image reacts to discards and is not an example of a card-play trigger.

## Clarifications already applied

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
