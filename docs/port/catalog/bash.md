# Bash and upgrade

Module: `Spire.Content.BoardGame.Cards.Bash`.
Basic Ironclad Attack, cost 2. Base hits for 2 damage; upgrade hits for 4.
Both then apply one Vulnerable token to that target. Existing Vulnerable affects
the hit and is consumed before the new token is applied. New Vulnerable does
not retroactively increase the same hit.

Values and metadata follow Python `cards/bash.py` and Java
`cards/BGRed/BGBash.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
Independent printed base/upgrade verification remains pending.
The shared hit and token arithmetic follows rulebook v2.30 pp.14/24.

`scripts.port_basic_card_fixtures bash` runs 96 actual Python card plays
across both variants, Strength 0/2, Weak 0/1, Vulnerable 0/1/3, enemy Block 0/3
and two RNG seeds. The shared catalog harness compares HP, Block, status tokens,
Energy, ordered card zones, RNG state, exact previews and codec round trips.
These cases are nonlethal; named-card on-death/replacement interactions are
not established. Rules use an ordered hit/debuff sequence and no name dispatch.
Printed verification and broader modifiers remain separate work.
