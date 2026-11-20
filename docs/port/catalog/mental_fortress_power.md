# Mental Fortress Power

Module: `Spire.Content.BoardGame.Powers.MentalFortress`, key
`MentalFortressPower`. Each actual stance change by its owner queues Block
equal to the current stacks, with no per-turn limit. Re-entering the same
stance is ignored. Other actors' stance changes do not trigger it. Ordinary
Block caps at 20 and only positive actual gains emit Block-gained facts.

Python defines this Power inline in `cards/mental_fortress.py`. Imported English
localization says to gain Block whenever switching stances. Inspected pinned
`BGPurple/BGMentalFortress.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` applies one stack (two upgraded) of
external `MentalFortressPower`; that external implementation is not in the
cached mod and was not inspected. Independent printed-card verification remains
pending. Shared delayed timing, ignored same-stance entry and Block cap follow
official rulebook v2.30 pp.12/17/24.

The definition composes an owner-scoped stance-change trigger, a stack quantity
converted to typed Block, and ordinary gain Block. 54 actual Python callback
sequences cover all starting stances, stacks 1/2/3, Block 0/19/20 and two seeds,
with six requested stance transitions per case. Tests compare resources and
RNG after draining deferred abilities; raw uncapped Python Block is retained
beside corrected expectations. They do not claim identical callback timing.

Additional tests verify captured stack amounts surviving later stacking/removal,
owner scope, no extra Block-gained fact at the cap, and simultaneous Mental
Fortress/Rushdown abilities resolved in either order. Later stance changes
continue to produce Block after Rushdown's turn limit is spent. Previews and
serialized queued state agree with execution, and renaming preserves mechanics.
No codec changes are needed. The [playable card](mental_fortress_card.md) is a separate conversion.
Copy/replay, passive modifiers and end-of-combat cleanup remain outside this
coverage; no learned transfer is claimed.
