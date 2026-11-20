# Passive conditional hit bonuses

`HitBonus` pairs a shared condition with a typed damage quantity. A Power can
declare a list of these modifiers alongside triggers and an optional stack
maximum. They bind only the Power owner and its stack count; no target choice
or entity-name dispatch is needed. Numerical scaling is explicit in the
quantity expression rather than implicit in the Power identity.

At hit-group entry, `Power.hit_bonus/2` sums the eligible live owner-bound
modifiers without changing state. `Hits` captures that sum with its existing
Strength, stance and vulnerability snapshots. The formula is ordinary base
damage plus Strength plus stance bonus plus passive bonus, followed by the
existing Weak/Vulnerable rules. Every hit and selected area member uses the
same captured modifier. Consequences expose `power_bonus` separately from
Strength and the base stance bonus, using the same value as execution.

Raw non-hit damage bypasses this path. A player's bonus does not modify enemy
hits, nor does it change the stance table's end-turn damage. Bonuses remain
separate from Strength's cap. Conditions and amounts inspect public state;
the modifier evaluates once even if a hit later changes the owner's resources.
Pure additive modifiers compose without choosing an order among Power IDs.

Reference behavior: Python Simmering Fury's
`wrath_normal_damage_bonus_per_stack` and `_outgoing_damage`, and inspected
pinned `powers/BGSimmeringFuryPower.java`, `stances/BGWrathStance.java` and
Simmering Fury localization at `6001b5c26cca103085d9cf36eb44b5f405c52cb9`.
They specify extra normal hit damage while in Wrath, not an extra end-turn
penalty. Individual printed-card checks remain pending. Official rulebook
v2.30 pp.14/17/24 supplies shared multi-hit, stance and token rules.

192 actual Python generic two-hit plays cover stacks 0/1/2/3, all stances,
Strength including 8, Weak/Vulnerable combinations, enemy Block and two seeds.
Tests compare resources, zones, RNG, previews and worker-state exchange.
Additional tests verify captured resource-dependent amounts/conditions,
multiple distinct Powers adding without a Strength increase, raw/incoming/end
damage exclusions, typed representation, renaming and strict decoding. This
does not establish complete passive-modifier or full-game parity.

Rule schema 19, trigger 20, card/catalog 23, enemy-pattern 18 and state 32
require explicit `hit_bonuses` Power metadata, including an empty list when
absent. Typed modifiers round-trip and malformed operations/units are rejected.
Combat envelope 4 embeds the versioned state and catalog; action and die-control
schemas are unchanged. Named Power/card conversions remain separate commits.
These are execution/representation checks, not evidence of learned transfer.
