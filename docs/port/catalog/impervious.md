# Impervious

Module: `Spire.Content.BoardGame.Cards.Impervious`. Rare Ironclad Skill,
cost 2. Gain 6 Block (8 upgraded), then Exhaust. The definition uses the shared
Block effect and played-card cleanup, preserving actual capped gain rather
than treating the printed amount as the resource delta.

Python `cards/impervious.py` and inspected Java `cards/BGRed/BGImpervious.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, values,
Exhaust and upgrade; Java confirms rarity/character. Printed-card verification
remains pending. Rulebook v2.30 p.24 supplies the player Block cap of 20.

The basic-card harness records 16 Python plays covering variants, starting
Block 0/19, draw-control state and two seeds. It retains raw uncapped Python
Block beside corrected expectations and compares payment, resources, physical
piles, RNG, previews, definition exchange and name invariance.

A full-catalog sequence plays Dark Embrace, Impervious and Body Slam. Both
Impervious variants and normal/near-cap Block are covered. Tests verify capped
Block before the Exhaust-triggered draw, then the same resource's damage
consequences, enemy Block consumed and HP lost without spending player Block.
Rulebook p.12/p.18 supports the deferred draw timing. This is execution and
representation evidence, not a Python callback-parity or learning claim;
unported modifiers remain in the final interaction audit.
