# Card acquisition from the Daze supply

`CardSupply` acquires existing physical supply copies when the requested count
is available. Returning Exhausted copies to `Zones.supply` is already supported;
see [Exhaust destinations](exhaust_destinations.md).

The official reprint rulebook v2.30 lists **10 Daze cards** on p.3, sets up a
separate unshuffled Daze deck on p.4, and says on p.24 to put a card from it on
top of the player's draw pile and return it when Exhausted. The p.18 rule about
running out explicitly addresses tokens; it does not explicitly address empty
Daze or Status decks. These pages were read from the official PDF. Searches
for an applicable written clarification did not establish an empty-Daze ruling.

Python's `ADD_TO_DRAW_TOP` resolver registers the supplied card definition and
appends the requested number of keys without consulting a supply. Wild Strike
and Power Through request one Dazed; Immolate requests two. Their ordinary
damage/Block and row behavior is defined in Python and imported text, but the
physical acquisition primitive is now implemented for sufficient-supply states.
Both variants of Wild Strike, Power Through and Immolate now compose it.

**Unresolved ambiguity:** When all ten physical Daze cards are in use, does a
gain fail or partially resolve, prevent the originating card from being played,
or require another procedure? No option has been selected as an official rule.
The question has been raised with the user for an official written source.
Python's unlimited creation must not be described as verified physical-supply
behavior. This question does not block unrelated remaining cards.

Source: [official rulebook v2.30](https://cdn.svc.asmodee.net/production-asmodeeca/uploads/2025/12/Slay_the_Spire_-_Rulebook_v2.30_Reprint_Web.pdf),
Python `engine.py`'s `ADD_TO_DRAW_TOP` branch and the three card modules, imported
English card text, and `known_gameplay_gaps.json`'s Power Through and Immolate
targeting qualifications. No Java source was consulted.

## Implemented sufficient-supply transition

The typed rule identifies a recipient, a full immutable card template and a
count. It selects matching existing copies across players' public supply zones
by structural mechanics, moves them to the recipient's draw top, preserves
known positions/contents, and records ordinary card-movement facts. Copies
return to the holder's supply on Exhaust and remain available to every player.
There is no new instance allocation, RNG use, card-play fact or Draw event.
Template keys do not control matching; renamed equivalent definitions match.
An explicit fixture/setup must supply physical Daze copies; the rule never
creates an unlimited pool or replenishes it automatically. A complete board-game
checkpoint should account for the ten Dazes across supply and player zones.

Insufficient supply raises an explicitly unresolved-rule error before movement.
This is an unsupported-state boundary, not an official ruling that the gain
fails, partially resolves or prevents playing its parent. No result or legal
play policy for those states is claimed. That ambiguity still needs resolution
before claiming full Daze-acquisition coverage. Preview reaches the same public
boundary rather than inventing a chance outcome or hidden information.

The shared `scripts.port_card_move_fixtures` generator has a parameterized
`--supply-cards` mode. Its 28 actual Python acquisitions compare top insertion,
known unchanged RNG and sufficient-count cases zero/one/two/ten, with and without
an existing draw pile. Python still uses duplicate definition keys; native
checks compare their definitions while preserving distinct physical copies.
Native tests also cover global two-player access, twenty reuse cycles without
allocation, template renaming, worker round trips, exact previews and explicit
shortage errors without partial acquisition. No Codec development versions changed.

```sh
python -m scripts.port_card_move_fixtures --supply-cards dazed --output elixir/test/fixtures/card_supply.json
```

## Acquiring card batch

The six definitions compose existing hit groups/Block, chosen row/player targets
and supply acquisition. Wild Strike costs one and hits for three/four, retains
its structural Strike trait, then gains one Daze. Power Through costs one,
grants three/four printed Block to a chosen player using the caster's card
modifiers, then gains one Daze for the caster. Immolate costs two, hits one
chosen row (including the Boss once) for five/seven, then gains two Dazes.

The shared generator's `--gain-cards` mode executes all three actual Python
parents and finishes source row-target choices. Its 288 cases cover both
variants, Strength/Weak/Vulnerable, enemy Block, current player Block, Dexterity,
nonlethal/lethal targets and two seeds. Raw source Block and draw piles remain
beside the Block cap, defeat-token cleanup and immediate-victory corrections.
Python can acquire Dazes after lethal damage, and its pending row-hit path can
acquire them before resolving the target. Native text order resolves the hit
before acquisition and stops on immediate victory. This matters for an empty
pool after a winning attack: no later acquisition is attempted.

Native entity coverage also checks different-player Block recipients versus
caster payment/Daze ownership, a chosen row plus Boss, two distinct acquired
physical cards, Double Tap copy/original acquisition, previews, worker state,
card history and identity-independent definitions. These checks assume enough
physical supply; the unresolved shortage case remains explicit. The native
state/rule API supports player recipients; the existing full Combat lifecycle
continues to validate a single-player encounter.

```sh
python -m scripts.port_card_move_fixtures --gain-cards wild_strike power_through immolate --output elixir/test/fixtures/daze_cards.json
```
