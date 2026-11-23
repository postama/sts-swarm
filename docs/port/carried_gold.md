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

Hand of Greed composes the ordinary hit resolver with a live typed comparison:
four damage plus three/five damage when carried Gold is at least ten. Gold is
neither gained nor spent. The shared `resource_attack_fixtures` generator in
`scripts/port_basic_card_fixtures.py` accepts Gold values and uses actual Python
legality and `PlayCard` transitions. Its 384 scenarios cover values
0/1/9/10/11/100, base/upgrade, hit modifiers, Block, payment and illegal plays.
Native tests additionally change the carried input between two plays and
verify persistence across a combat turn reset. Fresh printed numerical
verification remains pending; imported text establishes the threshold and
Python supplies the values. Regenerate with:

```sh
python -m scripts.port_basic_card_fixtures hand_of_greed --resource-attack --gold-values 0 1 9 10 11 100 --compact
```
