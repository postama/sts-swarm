# Finisher and upgrade

Module: `Spire.Content.BoardGame.Cards.Finisher`.
Uncommon Silent Attack, cost 1. Base makes one 1-damage hit per earlier Attack
this turn; upgrade uses 2-damage hits. The count is the shared typed
`attacks_played` resource and excludes the currently resolving Finisher.
Its completed play then contributes to later Finishers. Strength applies to
each hit, and Weak/Vulnerable are consumed once for the group.

## Evidence

Python `cards/finisher.py`, pinned Java `cards/BGGreen/BGFinisher.java` and
`actions/BGDamagePerAttackPlayedAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish values and prior-Attack
counting. Java subtracts the currently playing card. Independent printed base/
upgrade verification remains pending.

With no earlier Attacks, Finisher makes no hits but still consumes attack-level
Weak/Vulnerable. Rulebook v2.30 p.24's attack wording and the Java
`WEAKVULN_ZEROHITS` path support that distinction, also present in Python.
The shared hit resolver implements token cleanup without fake damage/hit
events; see [hit groups](../hits.md).

## Verification and limits

`scripts.port_finisher_fixtures` records 96 Python sequences across both
variants, 0/1/3 actual earlier Attack plays, Strength 0/2, Weak 0/1,
Vulnerable 0/1 and enemy Block 0/3. Tests compare HP, Block, tokens, Energy,
played-card counters and discard order. They check exact previews, worker
serialization and zero-hit event counts.

A consecutive-Finisher test verifies that later cards count earlier Finishers
without counting themselves. Card serialization and display-key invariance
preserve the compositional quantity and hit group. Correctness tests are not
evidence of learned transfer.

The Java/Python references also count virtual attacks/Shivs. Those actions,
copies/replays and related source lifecycle facts remain unported and are not
claimed supported by this catalog conversion. Printed verification remains
pending.
