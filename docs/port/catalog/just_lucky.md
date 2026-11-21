# Just Lucky

`Spire.Content.BoardGame.Cards.JustLucky` defines cost-0 Watcher common Attacks.
Deal one hit of damage 1 (2 upgraded). With current shared die face 1–3,
Scry 1 (2 upgraded); with face 4–6, gain 1 Block. Without a rolled face, only
the unconditional hit resolves. The upgrade changes damage and Scry count,
not Block. The public die-availability guard prevents a missing-face numerical
read. The branch uses the current modified face rather than the initial roll.

Python `cards/just_lucky.py`, imported localization and inspected pinned
`cards/BGPurple/BGJustLucky.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, die ranges,
Block, Scry counts and upgrade. The imported text repeats the hit in both
face ranges; Python/Java execute the hit unconditionally, including a synthetic
unrolled checkpoint. That absent-roll case is reference behavior, not a claim
that normal combat permits card play before locking its die. Independent
printed-card inspection remains pending.

The card composes ordinary hits, a guarded typed die comparison, Scry and
Block gain. Java selects a branch when queuing its use actions; Elixir selects
it after the hit, before the selected printed effect. Normal deferred hit
reactions cannot overtake this branch. Scry follows rulebook v2.30 p.24; Block
uses its official 20 cap and immediate victory uses p.13.

`scripts.port_just_lucky_fixtures` captures 360 actual Python scenarios across
both variants, every face and no roll, empty/short/long draw piles, at-cap
Block, all stances, Strength/Weak/Vulnerable, enemy Block and two seeds. Every
Scry subset is enumerated. Tests compare affordability at zero Energy, hit
results, corrected capped Block, choices, final zones, status tokens, unchanged
die/RNG, exact previews and worker exchange. Pending Scry timing is subject to
the already documented Python status-cleanup differences.

Native tests use changed current faces on opposite sides of the threshold,
preserve Energy 6 and the full die record, and verify the two Scry counts.
Four actual lethal Python examples retain its source behavior. On face 4 it
incorrectly gains Block after the final enemy is defeated; Elixir instead
skips both branches, keeps hidden order/RNG untouched and cleans up the card.
That is an explicit rule correction, not parity. Renaming preserves mechanics
and typed quantities; no card-name interpreter branch is introduced. Forced
Weave play, passive Block modifiers and multiplayer remain separate scope.
