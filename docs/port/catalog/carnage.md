# Carnage

Module: `Spire.Content.BoardGame.Cards.Carnage`. Uncommon Ironclad Attack,
cost 2, hit for 4 damage (6 upgraded). Both versions are Ethereal. Playing
the card uses ordinary discard cleanup; Ethereal only exhausts a copy still
in hand at its end-turn ability window.

Python `cards/carnage.py` and inspected Java `cards/BGRed/BGCarnage.java`
at `6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on cost, damage and
Ethereal across upgrades. Java also supplies rarity and character. Independent
printed-card verification remains pending. Shared end-turn and Dark Embrace
timing use rulebook v2.30 pp.12 and 18; see `../ethereal.md` for source evidence
and the correction to Python's discard-before-Ethereal ordering.

The basic-card harness compares 96 actual Python plays across both variants,
Strength, Weak, Vulnerable, enemy Block and two RNG seeds. It checks resources,
piles, RNG, previews, serialized definitions and mechanics invariance under
renaming. A combat integration test plays one physical copy, leaves another in
hand, and draws a third through Dark Embrace after the held copy exhausts.
The played copy stays discarded, the held copy exhausts, and the newly drawn
Ethereal copy survives that end turn without becoming Retained. The pending
end-turn state also round-trips through the combat codec. These are behavior
checks, not evidence of learned transfer; unported modifiers remain outside
the verified interaction set.
