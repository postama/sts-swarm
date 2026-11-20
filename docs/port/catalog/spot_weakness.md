# Spot Weakness

Module: `Spire.Content.BoardGame.Cards.SpotWeakness`. Uncommon Ironclad Skill,
cost 1. Gain 1 Strength if the shared die is 1–3 (1–4 upgraded), then discard.
Both variants remain playable and pay normally when the condition fails.
An unset roll skips the gain, following Python's explicit guard.

Python `cards/spot_weakness.py`, inspected Java `BGRed/BGSpotWeakness.java` and
`actions/BGSpotWeaknessAction.java` at
`6001b5c26cca103085d9cf36eb44b5f405c52cb9` agree on rolled-face thresholds,
cost and amount. Java's action always affects the local player and lacks
Python's explicit unset-roll exclusion. Python declares ANY_PLAYER, which its
solo simulator resolves to the local player. Elixir preserves that solo scope;
teammate selection remains unported, as with Sentinel. Independent printed-card
checks remain pending. Rulebook v2.30 p.12 supplies normal post-roll play timing
and p.24 supplies the Strength cap of 8.

The definition composes the shared die-availability predicate, a typed face
comparison, conditional execution and ordinary Strength gain. It reads the
current face, never the original roll or future RNG. Threshold magnitudes remain
visible alongside the shared comparison structure.

84 actual Python plays cover unset/1–6 faces, both versions, Strength 0/7/8 and
two seeds. Tests compare legal play, resources, piles, RNG, unchanged die,
previews and state/definition exchange. Additional cases use modified faces on
both sides of the upgrade boundary, then play Twin Strike to verify the Strength
bonus on each hit. Renaming preserves mechanics and the numeric thresholds
remain distinct. Multiplayer targeting and unported modifiers remain outside
coverage; tests do not establish learned generalization.
