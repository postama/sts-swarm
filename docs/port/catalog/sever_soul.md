# Sever Soul

Module: `Spire.Content.BoardGame.Cards.SeverSoul`. Uncommon Ironclad Attack,
cost 2. Hit for 3 damage, then choose one other hand card to Exhaust. The upgrade
hits for 4 and permits one or two Exhausts. If the remaining hand is empty,
the choice is skipped. Sever Soul finishes in discard.

Python `cards/sever_soul.py` and inspected Java `cards/BGRed/BGSeverSoul.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage,
ordering and bounds. Java also patches the selection screen to allow confirming
at one selected card when the upper bound is two and zero is forbidden. This
supports the upgrade's minimum-one behavior rather than forcing two Exhausts.
Java confirms rarity/character; the external `ExhaustAction` itself has not
been independently inspected. Printed-card verification remains pending.

`scripts.port_sever_soul_fixtures` records 96 nonlethal Python scenarios and
every legal subset across both variants, zero/one/three other hand cards,
Strength 0/2, Weak/Vulnerable absent or present, and enemy Block 0/3. Tests
compare exact damage, resources, status consumption, physical piles and retained
memory. They also check choice bounds, exact previews, serialized pending
states/definitions and renaming invariance.

Separate fixtures preserve Python's later Exhaust after a last-enemy lethal
hit. Elixir follows immediate victory (rulebook v2.30 p.13), skipping that
selection while retaining normal played-card cleanup. A second-enemy test
verifies that killing only the target keeps the choice required. This is an
explicit terminal-boundary correction, not raw parity for the lethal case.

A full-catalog upgraded Sever Soul/Dark Embrace sequence Exhausts two physical
Sentinels in one batch. The hit completes first; the selected copies move before
their four independent Energy/draw abilities can resolve, and Sever Soul enters
discard. Tests verify both one- and two-card upgraded selections and the final
resources and hand after resolving the batch. Timing follows rulebook p.12/p.18;
this is an Elixir interaction check rather than Python inline-callback parity.
