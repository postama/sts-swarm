# Prepared and upgrade

Module: `Spire.Content.BoardGame.Cards.Prepared`.
Common Silent Skill, cost 0. Base draws 1 then discards 1 hand card; upgrade
draws 2 then discards 2, clamping to available cards. Newly drawn cards are
eligible. Selected cards move as one declared batch and constitute one manual
discard action, while retaining per-card manual-discard facts.

Python `cards/prepared.py` and pinned Java `cards/BGGreen/BGPrepared.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` establish values, classification
and one discard action per play. Independent printed base/upgrade checks remain
pending.

`scripts.port_prepared_fixtures` records 72 Python scenarios across variants,
0/1/2 old hand cards, 0/1/3 draw cards, draw enabled/blocked and two seeds.
Tests compare every legal selected subset, final hand/draw piles, Energy,
Retain memory and exact RNG. Raw Python discard order remains beside corrected
expectations: selected cards move before Prepared's cleanup, per rulebook
v2.30 p.12. Python instead cleans up before its pending discard action, as
already documented for [Survivor](survivor.md).

The upgraded card's explicit batch timing moves both selected cards before
matching deferred abilities in one window. A full Reflex/Tactician interaction
checks both discarded copies, two per-card facts, one action fact, legal
reaction choices, Tactician's self-Exhaust/Energy and Reflex drawing only after
Prepared's cleanup. Printed-text deferral differs from Python's inline
per-card intrinsic callbacks; basic no-hook parity fixtures do not establish
parity of that competing callback timing.

Initial unknown draws stop previews. Public selections preview exactly;
card/worker serialization and display-key invariance preserve the batch rule.
Replacement rules, arbitrary chosen resolution order, copies/replays and
independent printed verification remain separate work.
