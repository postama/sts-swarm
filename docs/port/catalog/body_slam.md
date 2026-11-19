# Body Slam

Module: `Spire.Content.BoardGame.Cards.BodySlam`. Common Ironclad Attack,
cost 1 (0 upgraded). Its ordinary hit reads current player Block as the base
damage. Block is not spent by using it as a quantity; Strength and Weak/Vulnerable
apply through the same hit rules as other Attacks.

Python `cards/body_slam.py` and Java `cards/BGRed/BGBodySlam.java` pinned to
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree. Java reads current Block on use,
calculates normal attack damage, and confirms cost reduction, rarity and
character. Independent printed-card verification remains pending. Rulebook
v2.30 p.24 supports the general hit modifiers and damage/Block relationship.

The definition composes a live typed Block resource read, explicit conversion
to damage, and an ordinary hit group. No Body Slam-specific effect is added.
The shared basic-card harness captures 384 Python plays across both variants,
Block 0/1/7/20, Strength 0/2, Weak 0/1, Vulnerable 0/1/3, enemy Block 0/3 and
two seeds. Tests compare exact resources, statuses, zones, RNG, previews and
definition exchange, including zero-damage hits and lethal damage.

A full-catalog sequence gains Block with Shrug It Off, plays one upgraded Body
Slam, takes Block-absorbed damage, then plays another physical copy. It verifies
that each hit reads current Block, preserves player Block, adds Strength once,
and exposes enemy Block consumed and HP lost from the same resolver. This is
execution/consequence evidence, not a claim of learned arithmetic transfer.

Lethal rows now retain raw Python Vulnerable beside the official p.13 enemy
token-cleanup correction: defeated enemies lose their tokens. See
[defeated-token behavior](../defeated_tokens.md). These rows are corrected
expectations rather than unconditional raw status parity.
