# Ethereal and end-turn card abilities

Authority: rulebook v2.30 p.12 end-turn ability order, p.18 Dark Embrace/Ethereal
FAQ, and p.24 keyword definitions. The
[official rulebook](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf)
is the source of truth. These are shared keyword/timing rules; this port does
not verify any additional printed catalog entity.

Card definitions carry an explicit Ethereal flag. Installation derives a
copy-bound end-turn trigger whose body is ordinary hand-to-Exhaust movement.
Cards can also define intrinsic `card_turn_end` abilities using the shared
trigger type. At end turn, one simultaneous window contains ordinary end-turn
events and one card-end-turn event for each copy then in hand. Players choose
ability order. Each card-end-turn ability checks that its copy is still in hand
when resolving, so a card moved by another ability is not exhausted twice and
its hand-only text does not execute from another zone. Ethereal applies even
when the same card also has inherent Retain. A
[temporary per-copy grant](retain_grants.md) suppresses Ethereal under the
documented Python-derived precedence; that overlap lacks printed verification.

An Ethereal movement's generated reactions, and reactions they generate, carry
causal tracking in the combat checkpoint. Cards drawn by these abilities are
protected from this turn's discard step. They receive no new card-end-turn
event, so their end-turn text and Ethereal are ignored this turn, as required
by the FAQ. They gain no prior-turn Retain memory from this exception.
Leaving hand clears the exception. Unrelated end-turn draw abilities do not
inherit it. Protection and causal IDs clear before enemy actions.

The tracking reads authoritative movement/draw consequences, the same
consequences exposed by action previews. Unknown draws stop before their
identities or abilities are revealed. Worker checkpoints include protected
copies and causal reaction IDs; model observations include those already-known
facts and legal discard choices.

## Verification

`scripts.port_ethereal_fixtures` captures eight Python
`_resolve_end_turn_events` cases with the enemy-phase call mocked solely to
capture the pre-enemy cleanup boundary. Cases vary Retain/Ethereal overlap,
Exhaust-triggered draws and whether the newly drawn card is Ethereal. Elixir
tests compare hand/discard/Exhaust/draw piles, Retain memory and HP.
The synthetic Exhaust-draw ability exercises the FAQ interaction without
claiming a complete Dark Embrace Power implementation.

Focused tests additionally verify selectable simultaneous order, stale hand
guards, own end-turn text versus Ethereal order, per-copy memory cleanup,
descendant reactions, unrelated draws, leaving/re-entering hand, previews and
serialized checkpoint continuation. These establish supported transitions,
not learned understanding or complete Power timing parity.

Python's fixed cleanup path discards ordinary cards before exhausting Ethereal
cards. Elixir resolves Ethereal as an end-turn ability before the discard step,
allowing it to be ordered with other end-turn abilities. The simple boundary
fixtures agree on final piles; they do not conceal this timing difference.
Future cards with competing replacement, targeting or fatal-prevention rules
still require focused official-source review.

## Remaining scope

Chosen Retain, temporary Retain-all, orb/passive end-turn choices, ongoing
Power stacking and replacement rules remain unported. The causal exception is
implemented for draws caused by end-turn Ethereal Exhaust; it does not
generalize protection to unrelated end-turn draws without a rule source.
