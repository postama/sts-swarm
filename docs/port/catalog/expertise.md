# Expertise

Module: `Spire.Content.BoardGame.Cards.Expertise`. Uncommon Silent Skill,
cost 1. Draw until the hand contains 6 cards (7 upgraded). The card being
played has already left the hand. A hand at or above the target draws zero
and keeps its existing cards; there is no maximum-hand-size interpretation.
Insufficient draw supply simply produces fewer cards.

The definition composes ordinary draw with typed nonnegative subtraction:
target count minus current hand count, floored at zero. This preserves the
resource relationship in the model-facing tree without a special Expertise
operation. The draw request evaluates once before drawing successive cards.

Python `cards/expertise.py` and its inspected `DRAW_TO_HAND_SIZE` engine branch
supply the draw semantics. Pinned Java `cards/BGGreen/BGExpertise.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` confirms cost, targets 6/7, upgrade,
rarity and character. It delegates execution to the external `ExpertiseAction`,
whose implementation is not in this checkout and has not been independently
inspected. Independent printed-card verification remains pending. Rulebook
v2.30 p.18 confirms that hands have no maximum size, but does not independently
verify these card values.

`scripts.port_expertise_fixtures` records 160 actual Python plays across both
versions, other-hand sizes 0/5/6/7/9, draw supply 0/4, discard supply 0/3,
drawing enabled/blocked and two RNG seeds. Tests compare exact hand/draw/discard
piles, Energy, retained-copy memory and RNG. They cover threshold crossings,
reshuffles, exhausted supply, no-op draws and played-card cleanup exclusion.

Additional tests resolve two known top cards before stopping at one unknown
draw. Changing the hidden copy identity and RNG seed leaves the preview
identical. Full execution still reaches the target hand size. State/definition
exchange, exact deterministic previews and renaming invariance are checked.
This is evidence of simulator and information-boundary correctness, not learned
arithmetic or generalization.
