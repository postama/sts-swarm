# Tantrum

Module: `Spire.Content.BoardGame.Cards.Tantrum`. Uncommon Watcher Attack,
cost 1. Base hits once for 2; upgraded hits twice for 1 as one multi-hit group.
Then enter Wrath and put this physical copy on top of the draw pile. The hit
group uses the old stance and shared modifiers; Wrath entry affects later
Attacks, not earlier hits. No extra copy is created.

Python `cards/tantrum.py`, imported English localization and inspected pinned
`BGPurple/BGTantrum.java` at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`
agree on costs, hits, upgrade, Wrath and top-deck return. Java sets the external
UseCardAction rebound flag after its hits and stance action; that external
implementation was not inspected. Independent printed base/upgrade value
checks remain pending. Official rulebook v2.30 p.18 explicitly verifies the
Tantrum/Rushdown ordering: finish Tantrum's text and placement before the
triggered draw. Shared timing, immediate victory and multi-hit rules follow
pp.12/13/14/17.

The definition composes ordinary hits, a stance transition and an explicit
source-copy move from playing to draw. Placement is printed text rather than
an unconditional cleanup destination. This lets immediate victory stop before
unresolved stance/placement text. Ordinary fallback cleanup discards the copy
when the printed move was not reached. On normal completion the copy is
already in draw, so cleanup does not move or duplicate it. Public known-top
tracking derives from that same ordinary card movement.

384 actual Python plays compare all stances, hit modifiers, enemy Block,
Energy 0/1/2/6 and two seeds. They verify legal/rejected plays, resources,
stance changes, physical zones, RNG, previews and serialized state. Optional
draw fields in the shared hit/stance fixture generator preserve Eruption,
Empty Fist and Fear No Evil output unchanged. Lethal examples retain Python's
post-victory Wrath entry, Calm refund and top-deck return; Elixir follows
immediate victory and skips all three. A surviving second enemy permits
completion without retargeting remaining hits from the defeated target.

A full Rushdown/Tranquility/Tantrum sequence verifies the official FAQ using
the actual card and Power definitions. Rushdown draws Tantrum before the next
known card; playing the same returned physical copy again uses Wrath's bonus
but does not refresh Rushdown's turn limit. Hidden-pile tests verify that the
known Tantrum is drawn before preview requires chance for the remaining draw,
without revealing hidden order or RNG. Definitions and queued checkpoints
round-trip; renaming preserves mechanics. No new simulator grammar is needed.

Forced autoplay/Exhaust overrides, virtual card copies, passive modifiers and
end-of-combat cleanup remain required port work outside this coverage. The
ordinary play of a redrawn physical copy does not establish those behaviors.
No learned transfer is claimed.
