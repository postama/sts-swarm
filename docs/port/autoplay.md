# Free physical-card play

`Autoplay` plays one owned physical copy from hand, discard, Exhaust, a searched
draw pile or a public holding/playing zone without
paying its ordinary Energy cost. It reuses ordinary card-start binding and
cleanup rather than executing a hit as though it were a complete card play.
The played definition supplies kind, target policy, eligibility and destination.
The rule can carry an explicit structured body for this play, retaining typed
arithmetic such as an added Scry bonus without mutating the catalog definition.
Subsequent plays use the unchanged definition again.

Unplayable cards, active owner-scoped card-play blocks and other-hand trait
requirements suppress the play. `on_skip` explicitly chooses between leaving
the copy at its source and applying a discard fallback. `Autoplay.draw_one`
uses the discard fallback required by official v2.30 p.18. A single living enemy is
selected directly; multiple enemies use the existing scoped enemy choice.
An explicit unavailable target does not retarget. Target selection precedes
movement into playing for ordinary public sources, and an untargeted definition
cannot choose an enemy. A searched draw source first leaves the pile for the
playing zone, before checking requirements or choosing a target; a last-card
empty-draw requirement therefore sees the actual remaining pile.

Actor/source-card bindings in an overridden body belong to the new play.
Its retained-last-turn input is captured from the played copy before that copy
leaves hand. An enclosing retained card does not grant its own context to a
different copy. Power and event quantities can bind through the surrounding
rule normally while the new card context remains deferred until play begins.

`FinishCard` is an explicit continuation instruction for a free play. It uses
the ordinary cleanup path and records the completed card/kind facts once.
It survives target and nested card choices, finishes the inner card before the
outer printed continuation, and still runs at immediate victory. Other printed
effects stop at victory. An inner printed relocation is preserved rather than
duplicating the physical copy at cleanup. Ordinary paid card plays keep their
existing completion metadata; free-play finish instructions nest inside it.

## Sources, evidence and limits

This is the shared lifecycle prerequisite for Weave. Python
`_queued_card_playable`, `_play_scry_autoplay` and `_scry_autoplay_actions`
provide eligibility, zero-cost play and fresh enemy selection references.
The current verification workflow uses Python and written rules; Java source
is not a verification dependency. The Python reference explicitly uses
`played_cost=0`.
The repository records that no-more-cards restrictions suppress Weave, while
the mod leaves that interaction as a TODO. This port honors the shared block.
Rulebook v2.30 p.12 supplies physical playing/cleanup and printed order; p.13
supplies immediate victory. Independent printed Weave verification is pending.

Ten native tests cover free plays from each supported public zone, shared
damage/status rules, enemy choices, per-play body modification, nested Scry,
two sequential choice types, exact inner/outer cleanup order, real card/kind
facts, blockers, trait requirements, copy-specific retention, captured Power
quantities, normal Power/Exhaust/top-deck destinations, printed relocation,
lethal cleanup, previews and worker serialization. They verify the shared
lifecycle; they are not Python Weave replay parity or learned transfer evidence.

Scry now invokes [immediate card-specific discard rules](scry_inline.md), with
staging for multiple selections. [Weave](catalog/weave.md) has separate catalog
evidence and limits. Draw-and-play is described below; copies/replays and other
replacement rules remain unported. Generic deferred reactions keep their existing timing; this primitive
does not resolve all queued triggers in the middle of an enclosing printed body.

## Draw-and-play cleanup

`Autoplay.draw_one(owner, options)` composes a one-card DrawBranch, its scoped
physical `drawn` reference and the free-play lifecycle. Mandatory draw callbacks
finish first. If a callback moved that copy away, the hand-location condition
prevents duplicate play or movement. Empty/blocked draws do nothing. Previews
stop before unknown draw outcomes through the existing Draw chance boundary.

The `:exhaust_unless_power` cleanup policy Exhausts a successfully played
non-Power; a Power still remains in play. The policy survives target choices
and nested continuations. Ordinary failed requirements discard the attempted
copy without recording a successful card play. Card definitions carry a shared
`unplayable_destination` policy: the default is discard, while Dazed Exhausts
and returns to supply. This is the specific Daze exception on official v2.30
p.18 (rendered page checked). It records the ordinary Exhaust event, so Feel
No Pain can trigger, without fabricating a successful card-play fact.

The shared `queued_fixtures` generator in `scripts/port_card_play_fixtures.py`
accepts optional actual parent cards. Its 384 generic cases execute actual
Python draw/queue, ordering and legal queued-play actions across fixed/X costs,
Attacks, Skills, Powers, failed requirements, Status/Curse/Dazed, blocked/empty
draws and reshuffles. Raw Python state is preserved beside the official Daze
correction: Python discards an unplayable queued Dazed, whereas the FAQ Exhausts
it. Native coverage also verifies the resulting Feel No Pain reaction,
mandatory movement guards, previews and worker exchange. Development schema
versions are unchanged. Regenerate with
`python -m scripts.port_card_play_fixtures --queued`.

Havoc composes `draw_one` with `:exhaust_unless_power`, at source costs one/zero.
Its 384 actual-card fixture cases include failed card plays and both upgrades.
Python cleans up Havoc before its queued child is played; the native physical
parent stays being played until its immediate nested text finishes, following
p.12. The generator retains raw source discard order and an explicit corrected
order for failed children discarded before Havoc. Native target and nested
Scry choices verify the parent's held cleanup, scoped child target, free cost,
retained forced-Exhaust destination, worker exchange and completed play facts.
Regenerate with `python -m scripts.port_card_play_fixtures --card havoc`.

Mayhem composes sequential `draw_one` iterations, with an explicit reaction
checkpoint after each completed card. The activation snapshots its stack
count, uses one shared once-per-turn budget, and does not spend Energy on its
children. Its cards cost two/one and each grant one stack. Existing ActivePower
machinery supplies manual activation and Python's unused end-turn fallback;
the latter remains a source convention pending a written timing clarification,
as for the other clickable Powers. The imported text says once per turn and
does not independently establish mandatory unused activation.

`queued_fixtures` accepts an actual Power and stack values. Mayhem's 576 source
activation cases compare actual `UsePower`, queued-play and `ContinueAutoplay`
paths for stacks one/two/three. For Dazed, the corrected path performs the
ordinary source Exhaust callback before continuing to the next draw; it does
not leave a discarded Dazed available for reshuffle. Raw uncorrected source
state is also retained. Native tests verify inter-card Envenom, checkpoint
worker exchange, physical stacking, fallback, manual-use suppression and
next-round renewal. Regenerate with
`python -m scripts.port_card_play_fixtures --power mayhem` and the basic-card
generator's `mayhem` argument.

The existing checkpoint waits for all pending reactions. Interactions with
unrelated simultaneous abilities still inherit that scheduler limitation;
these tests do not establish complete nested-ability ordering in those windows.

## Explicit multiplication and final Exhaust

The typed `copies` count optionally reserves an explicit multiplier for this
free play. A positive count uses the existing copies-before-original wrapper
and does not consume waiting multiplication Powers, as official v2.30 p.19
allows only one multiplication effect per original. The selected definition
must be replay eligible; a custom body override cannot be combined with an
explicit multiplier. Zero keeps ordinary Power-grant selection. Free X plays
use X zero. Hidden direct draw-source previews stop before definition lookup;
an unordered search makes the selected ID deterministic without exposing the
rest of the pile's order.

`cleanup: :exhaust_after_play` forces the physical original's final Exhaust.
The existing non-Power Havoc cleanup now uses the same enforced finish. If card
text moved the physical copy elsewhere, such as Tantrum returning to draw top,
`FinishCard.force_destination` moves it from there into its proper Exhaust
destination. An already Exhausted or returned-to-supply copy does not Exhaust
again. Nested choices preserve this finish policy through worker exchange.
This is physical-original cleanup; the unresolved virtual-copy Exhaust question
under [free copies](card_copies.md) remains separate.

The shared `search_double_fixtures(parent_cards=...)` generator executes actual
Python search, selection and queued copy/original plays. Its 216 generic cases
cover fixed/X costs, Attack/Skill kinds, Exhaust/Rebound destinations, invalid
plays, last-card conditions, spare draw contents, modifiers and RNG. These
probes have no draw callbacks, so the source's early shuffle and the native
text-ordered late shuffle agree on final effects and pile order. Native tests
also cover waiting Power grants, real Tantrum topdeck/Exhaust, nested Third Eye
choices and unknown-source previews. Development Codec versions are unchanged.

```sh
python -m scripts.port_card_play_fixtures --search-double
cd elixir
mix test test/explicit_copy_play_test.exs
```

Omniscience's registered definition composes this lifecycle with a filtered
draw search and a final shuffle. Imported text orders the two plays and
physical Exhaust before shuffling; Python's selection handler shuffles before
its queued plays, and Python cleans up the parent before those plays. Native
Omniscience follows the text order and holds the parent in `playing`. A child
reaction checkpoint precedes the shuffle and parent cleanup, preserving the
ordinary card-completion ability window (v2.30 p.12); it retains the existing
all-pending checkpoint limitation described above.

The same fixture generator's 432 real Omniscience plays cover both costs,
insufficient Energy, all nine probe modes, spare-pile sizes, modifiers and
seeds. Raw Python snapshots are retained beside Block-cap and parent-cleanup
corrections. These simple probes do not draw, so final RNG/piles agree despite
the different shuffle timing. A native actual-Finesse scenario verifies the
intentional timing correction by drawing both cards in their original order
before shuffling the now-empty pile, with no RNG consumption. Other native
scenarios cover independent targets, nested Third Eye/Scry choices, actual
Feel No Pain windows after the physical child and parent, empty searches and
final victory during the first copy. Virtual-copy Exhaust cleanup remains the
separately documented unresolved question.

```sh
python -m scripts.port_card_play_fixtures --card omniscience
cd elixir
mix test test/omniscience_test.exs
```
