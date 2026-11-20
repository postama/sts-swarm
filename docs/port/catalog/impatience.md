# Impatience

Module: `Spire.Content.BoardGame.Cards.Impatience`. Uncommon colorless Skill,
cost 0, draw 2 cards (3 upgraded) if no Attacks remain in hand when the printed
effect starts. The card can still be played with Attacks in hand; it simply
does not draw. It discards normally after printed resolution. Attacks drawn by
the effect do not stop the remaining draws.

Python `cards/impatience.py` and the engine's `max_attacks_in_hand` guard supply
the complete condition. Inspected Java `BGColorless/BGImpatience.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, kind, rarity, draw
counts, an Attack-sensitive glow, and delegation to external
`ConditionalDrawAction`. That external action and the video-game localization
key `Impatience` were not independently inspected. Printed-card verification
remains pending; Java delegation alone is not treated as complete parity.

The definition composes a filtered public-hand count snapshot, equality to zero
and ordinary draw. It adds no entity-specific engine operation. The count is
evaluated once before drawing and ignores Attacks in discard or other zones.

256 actual Python plays compare both versions across eight hand-kind patterns,
draw restrictions, empty/partial/full draw supplies, reshuffles and two seeds.
Tests compare legal play, exact physical piles, Energy, RNG, state/definition
exchange and hidden-information preview boundaries. A known-draw integration
test discards the last Attack with Survivor, then verifies that drawing an
Attack first still completes Impatience's full draw. Mechanics remain unchanged
under renaming. These are execution/representation checks, not learning evidence.
