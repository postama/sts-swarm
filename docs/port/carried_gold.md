# Carried Gold as a combat input

`Actor.gold` preserves the player's nonnegative carried Gold for card rules
that read it. `Quantity.resource(owner, :gold)` has a distinct `:gold` unit;
thresholds compare Gold with Gold and convert a result to damage or Block only
through explicit expressions. State observations and worker serialization retain
the exact value, and ordinary combat effects do not spend or change it. Enemies
have zero carried Gold. Development schema versions remain unchanged.

This provides the state input needed by Hand of Greed's imported ten-Gold
threshold and Python's `player_gold` check. It does not introduce rewards,
acquisition, shops, or other run transitions. Native coverage verifies the
threshold boundaries, preserved magnitudes, live evaluation, unit distinctions,
resource validation, previews and state/rule exchange. Actual card-source
comparisons belong to its catalog verification.
