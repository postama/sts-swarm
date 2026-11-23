# Card acquisition from the Daze supply

This acquisition mechanic is not implemented yet. Returning Exhausted copies
to `Zones.supply` is already supported; see [Exhaust destinations](exhaust_destinations.md).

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
physical acquisition primitive and these cards remain unported.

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
