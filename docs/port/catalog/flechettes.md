# Flechettes

Module: `Spire.Content.BoardGame.Cards.Flechettes`. Uncommon Silent Attack,
cost 1. Deal one 1-damage hit per Skill in hand; upgraded adds one extra hit,
including when the hand contains no Skills. The physical Attack copy leaves
hand before counting and discards after the group. Other card kinds and Skills
in other zones do not add hits.

Python `cards/flechettes.py`, inspected Java `cards/BGGreen/BGFlechettes.java`
and `actions/BGFlechetteAction.java`, and imported English localization agree
on cost, per-Skill hits and the upgrade's extra hit. Reference commit:
`6001b5c26cca103085d9cf36eb44b5f405c52cb9`. The Java action enumerates Skills
before queueing its individual DamageActions. Independent printed-card checks
remain pending. Shared multi-hit behavior follows rulebook v2.30 pp.14/24:
all hits target the same enemy, Strength modifies every hit, and Weak/Vulnerable
are consumed once per Attack. Enemy defeat clears tokens under p.13.

The definition composes a public-hand Skill-count snapshot, ordinary count
addition and one shared hit group. No dedicated damage-per-Skill resolver or
entity-name dispatch is added. Its structure preserves the difference between
the hit magnitude and the number of hits for execution and model inputs.

384 actual Python plays cover both definitions, Skill counts 0/1/3, mixed
non-Skill kinds, Strength, Weak, Vulnerable, enemy Block and two seeds. Tests
compare legality, HP, Block, statuses, Energy, piles, RNG, hit facts/counters,
preview/execution equality and serialization. Zero-hit base plays consume the
Attack's applicable status tokens without emitting hit facts. Additional tests
play Impatience first (removing a counted Skill despite its draw being blocked
by Flechettes in hand), and stop a lethal group without retargeting another
enemy. Renaming leaves mechanics unchanged. Unported modifiers/replays remain
outside these checks; no learned transfer is claimed.
