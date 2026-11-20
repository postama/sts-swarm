# Metallicize card

Module: `Spire.Content.BoardGame.Cards.Metallicize`. Uncommon Ironclad Power,
cost 1 (0 upgraded). Both apply one stack of the shared end-turn Block ability.
Playing the card grants no immediate Block. Physical copies stay in Powers
throughout combat rather than entering discard or reshuffles.

Python `cards/metallicize.py` and inspected Java `cards/BGRed/BGMetallicize.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on costs, applied amount,
upgrade, kind and metadata. The external `MetallicizePower` implementation was
not inspected, and independent printed-card verification remains pending. See
[Power evidence](metallicize_power.md) for official end-turn ordering and Block
reset/cap sources.

16 actual Python plays compare payment, physical placement and unchanged
resources before end turn. Further tests play two copies, verify two stacks
with no immediate Block, serialize the pending end-turn state, and run two
successive rounds against a 3-damage enemy. The 2 Block protects HP on both
rounds, resets at each Player Turn, and neither physical Power returns to hand.
A zero-Energy upgrade test verifies affordability and unchanged ability strength.
The shared harness checks previews, definition exchange and mechanics under
renaming. Full-scope replay parity, end-of-combat cleanup and unported modifiers
remain outside coverage; no learned behavior is claimed.
