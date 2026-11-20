# Bludgeon

Module: `Spire.Content.BoardGame.Cards.Bludgeon`. Rare Ironclad Attack,
cost 3, hit for 7 damage (10 upgraded). Both definitions use the ordinary hit
group with a typed numeric damage value, not a distinct large-damage mechanic.

Python `cards/bludgeon.py` and inspected Java `cards/BGRed/BGBludgeon.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage and upgrade;
Java confirms rarity/character. Independent printed checks remain pending.

The basic-card harness records 96 actual Python nonlethal plays across variants,
Strength 0/2, player Weak 0/1, target Vulnerable 0/1/3, target Block 0/3 and two
seeds. Tests compare exact resources, statuses, piles, RNG, previews and
definition exchange, including mechanics invariance under renaming.

Additional tests reject the card at 2 Energy, then verify payment at 3 Energy
and an overkill hit: printed/modified damage remains numeric, enemy Block
absorption and bounded HP loss are separate, and defeat clears remaining
tokens under rulebook v2.30 p.13. Fully blocked hits against uncapped enemy
Block still consume one attacker Weak and one target Vulnerable, while target
Weak remains for its own later attack (p.24). These checks support resource
consequence correctness, not learned numerical generalization. Unported
modifiers remain in the final interaction audit.
