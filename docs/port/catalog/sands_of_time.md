# Sands of Time

Module: `Spire.Content.BoardGame.Cards.SandsOfTime`. Uncommon Watcher Attack,
cost 2, Retain. One hit deals 3 damage plus 2 per other card with the Retain
trait in hand (3 per card upgraded). Prior-turn retention memory is not the
condition: freshly drawn Retain cards count, and previously Retained cards
without the trait do not. The played copy is outside hand and cannot count itself.

Python `cards/sands_of_time.py` and inspected Java `BGPurple/BGSandsOfTime.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage, scaling
and upgrade. Java counts `selfRetain` traits and explicitly excludes the card
being played. Independent printed-card verification remains pending. Shared
played-card exclusion, retention memory and hit modifiers follow rulebook
v2.30 pp.12/18/24.

The definition composes a filtered public-hand Retain-trait count, ordinary
numeric scaling, explicit count-to-damage interpretation and one hit. It does
not reuse Windmill Strike's different last-turn-memory condition.

192 actual Python plays vary other Retain counts 0/1/3, all/none prior-turn
memory, both definitions, hit modifiers, Block and two seeds. Tests compare
resources, HP, physical piles, memory, RNG, previews, state/definition exchange
and mechanics under renaming. Another sequence plays one Sands, redraws it
through Warcry, topdecks Windmill Strike, then plays the other Sands: a fresh
Retain trait still counts, but the topdecked copy no longer does. A full turn
transition proves that Retaining a lone Sands does not add its own trait to
damage. Copy/replay and unported modifiers remain outside coverage; no learned
understanding is established by passing these checks.
