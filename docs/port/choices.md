# Chosen-card effects and printed-text continuations

`ChooseCards` is a bounded decision over a public hand, discard or Exhaust
zone. Its minimum/maximum are typed counts and its body is an ordinary shared
rule program. Each selected physical copy binds the scoped chosen-card
reference before that body executes. Actor/source references bind independently.
Selection does not dispatch on a card name.

The interpreter pauses at the decision and stores the remaining ordered rules.
Nested sequences and repeated effects preserve their continuations; repeat
counts snapshot on entry rather than changing as cards leave hand. Optional
choices include the empty subset. Required counts clamp to the available cards,
and an empty source skips the impossible effect. Candidate lists and selections
use source-zone order, matching Python's canonical index combinations. Selecting
an arbitrary resolution order is a separate mechanic.

Printed effects may draw before requesting a choice, so new hand cards can be
eligible. A played card stays in the being-played zone while the choice is
pending. Its cost is already paid; its remaining text and cleanup finish only
after all decisions. Queued reactions cannot overtake a printed decision.
Reaction bodies can also pause and resume. End-turn Ethereal causal tracking
survives an intervening choice, including subsequent protected draws.

## Interface and worker exchange

`Choices.available/1` lists legal physical-copy subsets.
`Choices.resolve/3` executes one selection; previews use the same continuation
path and stop before hidden draws. Combat exposes tagged
`{:choose_cards, copies}` actions. Deterministic previews that reach another
decision report `requires_choice`; uncertain draws report `requires_chance`.

State schema 15 stores the choice spec, evaluated bounds, public candidates,
ordered continuation, optional frozen playing-card completion and Ethereal
causal flag. Decoding verifies candidates and bounds against the actual source
zone and checks that a pending playing-card completion has a physical copy.
No hidden draw-zone selection is supported or exposed. Shared
[card eligibility predicates](card_filters.md) filter public copies before
count clamping, using catalog context preserved privately with the continuation.
Explicit [batch timing](batch_transfers.md) distinguishes one simultaneous
movement effect from ordered per-copy bodies.

## Evidence and verification

The official rulebook v2.30 p.12 establishes choosing card decisions, keeping
the played card outside hand/discard, resolving printed effects in order and
waiting until that text finishes before triggered abilities resolve. The p.18
FAQ establishes the Exhaust/Ethereal draw exception. The
[official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
is authoritative; individual cards still require their own source checks.

`scripts.port_choice_fixtures` uses actual Python legal actions and card plays
for 16 hand-size/bound cases, comparing every legal chosen subset and its
resulting hand/discard/Exhaust piles and Energy. Python includes simple
pre-known choices in the initial play action; Elixir exposes the same decision
as a serializable mid-resolution action. These comparisons establish equivalent
simple legal selections and results, not identical action encoding.

Focused tests cover empty/short sources, invalid subsets, source memory,
draw-then-choose, nested/repeated choices, costs, delayed cleanup, deferred
reactions, playing-card exclusion, reaction continuations, Ethereal causality,
unknown previews and strict worker round trips. They do not establish learned
generalization.

## Remaining scope

User-selected resolution order,
draw-pile inspection, Scry, target-choice continuations, copy/replay choices and
mixed card/orb decisions remain unported. This is the continuation core for
public-zone card subsets, not the full Python choice inventory.
