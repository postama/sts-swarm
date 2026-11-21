# Deflect

`Spire.Content.BoardGame.Cards.Deflect` registers `BGDeflect` and `BGDeflect+`.
Both are zero-Energy common Silent Skills. Gain one Block (two upgraded), then
gain a separate one Block if the owner currently holds at least one Shiv.
Holding more tokens does not scale the bonus, and playing Deflect spends none.
Both grants use the shared Block cap and produce their own actual-gain facts.

The definition composes a live typed Shiv resource comparison with ordinary
Block effects and sequencing. It preserves two grants rather than folding the
conditional amount into one number, retaining the distinction needed for
Block modifiers and abilities.

Python `cards/deflect.py`, imported English localization and pinned
`cards/BGGreen/BGDeflect.java` plus `actions/BGGainBlockIfShivAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on values, ordering, held-token
condition, cost and metadata. Java separately applies Block modifiers to the
conditional grant. Independent printed-card checks and shared Dexterity/Block
modifier ports remain pending. The cap follows the separately documented
official [Block rule](../block.md).

`scripts.port_deflect_fixtures` executes 48 actual Python plays across both
variants, held pools 0/1/5, initial Block 0/18/19/20 and two seeds. Raw Python
Block remains beside cap-20 expectations. Tests compare resources, unchanged
token counts, Attack/card counters, piles and RNG, with exact previews and
state/definition round trips. Traces verify one versus two grants and the sum
of actual capped gains. Definition renaming preserves mechanics.

Native coverage checks actual Blade Dance gains followed by Deflect, token
spending and a later unboosted Deflect; only the owner's pool matters. A generic
Block-gain ability verifies distinct facts for two positive grants, one fact
when the first grant fills the cap, and no facts when both grants gain zero.
These checks do not establish learned understanding, full catalog coverage,
multiplayer component sharing or potion/copy/replay behavior.
