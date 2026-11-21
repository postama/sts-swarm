# Third Eye

`Spire.Content.BoardGame.Cards.ThirdEye` defines cost-1 Watcher common Skills:
gain 2 Block then Scry 3, or gain 3 Block then Scry 5 when upgraded. Shared
Block gain and Scry rules supply the complete printed body. Payment occurs
before Block; Block resolves before inspection. The physical card stays in
playing during a Scry decision, then enters discard after that decision.

Python `cards/third_eye.py`, imported localization and inspected pinned
`cards/BGPurple/BGThirdEye.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, amounts, order, kind
and upgrade. Java delegates Scry to the external `ScryAction`, whose code has
not been inspected; the shared rule follows official rulebook v2.30 p.24.
Independent printed-card inspection remains pending. Player Block saturates
at the official p.24 limit of 20, correcting uncapped Python outcomes.

`scripts.port_third_eye_fixtures` captures 192 actual Python play scenarios
across both variants, draw sizes 0/1/3/6, Block 0/19/20, draw restriction
on/off, Energy 0/1 and two seeds, enumerating every resulting Scry selection.
Tests preserve raw Python Block beside corrected expectations and compare
affordability, costs, Block, revealed copies, subset choices, final piles,
Skill/draw facts, RNG and worker exchange. Hidden previews stop after Block
and before inspection; revealed choices preview exactly. Python places the
card before its target/inspection follow-up; Elixir's pending-card lifecycle
keeps it in playing until completion, so parity claims cover the stated
resources, revealed decision and completed outcomes rather than identical
intermediate card placement.

A native interaction starts at 19 Block: upgraded Third Eye gains exactly one
actual Block before its Scry decision. A deferred Block-gained ability cannot
overtake the decision; afterward it grants one Energy from that actual gain,
paying for Body Slam's 20-damage hit. The inspected top order remains known.
No new entity-specific engine operation or identity-based representation is
introduced. Card renaming preserves mechanics, including typed Block and Scry
counts. Weave forced-play timing, passive Block modifiers and multiplayer
remain separate work; tests do not establish learned transfer.
