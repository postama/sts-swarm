# Simmering Fury card

Module: `Spire.Content.BoardGame.Cards.SimmeringFury`. Uncommon Watcher Power,
cost 2 for both variants. Apply one Simmering Fury stack (two upgraded), then
place the physical copy in the Power area. The shared
[passive Power](simmering_fury_power.md) changes later normal hits while in Wrath;
there is no immediate hit or Strength grant.

Python `cards/simmering_fury.py`, imported localization and inspected pinned
`BGPurple/BGSimmeringFury.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, stack counts, upgrade
and metadata. The mod's art path says `skill`, but its declared card type and
Python definition are Power. Independent printed-card verification remains
pending. Shared Power placement, multi-hit, stance and token behavior follow
rulebook v2.30 pp.6/14/17/24.

16 actual Python plays compare payment, resources, physical placement and RNG
through the standard catalog verifier. Direct checks reject play at one Energy
and verify exact one/two-stack application at two Energy without immediate
effects. Full combat sequences play Tranquility and Crescendo, then Flying
Sleeves, Empty Fist and another Flying Sleeves. They verify that each Wrath hit
gets the passive bonus before Vulnerable, that the multi-hit consumes one
Vulnerable token, that Empty Fist's hit keeps the old Wrath bonus, and that the
next Attack loses it after Neutral entry. The Power persists across the turn
boundary without affecting end-turn damage or Strength.

A second interaction combines base/upgraded physical Powers into three stacks
with 8 Strength. Both later Flying Sleeves hits deal 13, keeping Strength at 8
and exposing the passive bonus separately. Previews and serialized combat
checkpoints agree with execution; the standard verifier checks renaming and
definition exchange. No new engine grammar is needed beyond the shared passive
modifier. Other passive modifiers, copy/replay, multiplayer and end-of-combat
cleanup remain outside coverage; no learned transfer is claimed.
