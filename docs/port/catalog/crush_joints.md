# Crush Joints

Module: `Spire.Content.BoardGame.Cards.CrushJoints`. Uncommon Watcher Attack,
cost 1. Hit for 1 (2 upgraded), then apply 1 Vulnerable if the player is in
Wrath. Discard normally. The debuff is applied after the hit and any consumption
of a pre-existing Vulnerable token; it never amplifies its own preceding hit.

Python `cards/crush_joints.py` and inspected Java `BGPurple/BGCrushJoints.java`
plus `actions/BGCrushJointsAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on order, cost, damage,
condition and upgrade. The Java action explicitly checks `BGWrath`. Independent
printed-card checks remain pending. Shared timing, defeat cleanup, stances and
modifiers follow rulebook v2.30 pp.12/13/17/24.

The definition composes an ordinary hit, shared stance predicate and capped
Vulnerable application. 384 actual Python plays span all stances, Strength,
Weak, target Vulnerable 0/1/2/3, Block and two seeds. Tests compare resources,
piles, RNG, previews and exchange, including consumption before reapplication.
Synthetic hit-triggered stance changes cannot alter the current card's printed
conditional. An Eruption/Crush Joints/Flying Sleeves sequence verifies that only
the later Attack benefits from newly applied Vulnerable. Lethal cases retain
Python's raw result but follow the official expectation of no tokens on the
defeated target. Mechanics are invariant under renaming. Immunities, passive
modifiers and copy/replay remain outside coverage; no learned transfer is claimed.
