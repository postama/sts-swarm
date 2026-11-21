# Cut Through Fate

`Spire.Content.BoardGame.Cards.CutThroughFate` defines cost-1 Watcher common
Attacks. Base: one hit of damage 1, Scry 2, then draw 1. Upgrade: damage 2,
Scry 3, then draw 1. The chosen enemy is bound before play. Ordinary hit,
Scry and draw rules execute in printed order without identity-based dispatch.

The hit and its consequences precede inspection. The draw waits for the Scry
decision. Kept cards remain in their original order and form the known draw
prefix; discarding all known cards can make the follow-up draw uncertain.
If Scry discards the entire draw pile, the draw may reshuffle those discarded
copies, but the currently resolving attack stays in playing until completion
and cannot be shuffled or redrawn during its own body. Draw restriction blocks
the draw while leaving the hit and Scry active.

## Evidence

Python `cards/cut_through_fate.py`, imported localization and inspected pinned
`cards/BGPurple/BGCutThroughFate.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, amounts, order, kind
and upgrade. Java delegates inspection to external `ScryAction`, whose code
has not been inspected. Independent printed-card inspection remains pending.
Shared Scry and immediate victory follow rulebook v2.30 pp.24/13; multi-hit
status timing follows p.14.

`scripts.port_cut_through_fate_fixtures` captures 160 nonterminal Python
scenarios and 680 completed selection outcomes. Cases vary both variants,
empty/short/long piles, draw restriction, affordability, two seeds, all stances,
Strength/Weak/Vulnerable and enemy Block. Tests compare legal plays and every
Scry subset, hit HP/Block, final status tokens, draw/hand/discard order, Energy,
RNG, completed Attack/draw facts and worker continuation. Elixir consumes hit
modifiers when the hit group finishes; Python can retain pending status cleanup
during its Scry pause. Final outcomes agree in these cases; identical arbitrary
intermediate status-hook timing is not claimed.

Native tests verify exact previews through kept known cards, chance boundaries
after discarding the inspected window, and reshuffles excluding the playing
copy. Two additional actual Python lethal examples preserve its erroneous
post-victory draw. Elixir instead stops before Scry/draw when the hit defeats
the final enemy, leaves hidden order and RNG untouched, and completes physical
card cleanup. Tests compare these intentional rule-based expectations rather
than accepting Python's terminal behavior.

This is a composition of existing mechanics. Renaming preserves the structure
and typed damage/count magnitudes. Weave forced-play timing, passive draw/hit
replacements and multiplayer remain separate unported scope; passing these
tests does not establish learned transfer.
