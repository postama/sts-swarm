# Headbutt and upgrade

Module: `Spire.Content.BoardGame.Cards.Headbutt`.
Uncommon Ironclad Attack, cost 1. Base hits for 2; upgrade hits for 3.
Then choose a discard card, if available, and put it on top of draw.
The playing copy is not in discard and cannot select itself.

Python `cards/headbutt.py` and Java `cards/BGRed/BGHeadbutt.java`, pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`, establish reference values,
order and classification. Independent printed checks remain pending.
Rulebook v2.30 p.12 supplies the playing-area/ordered-text boundary and p.13
immediate combat end.

`scripts.port_headbutt_fixtures` captures 32 Python scenarios across variants,
Strength, Weak, Vulnerable and empty/two-card discard piles. Tests compare every
legal selected copy, hit resources, Energy and ordered final piles. Placing a
copy also records its known top identity. Exact choice previews, worker/card
serialization and display-key invariance are checked.

A triggered draw after cleanup sees the selected known card exactly. A lethal
hit against the last enemy skips the later movement, consistent with the
immediate terminal boundary. Copy/replay ordering, other reactive modifiers
and independent printed verification remain separate work.
