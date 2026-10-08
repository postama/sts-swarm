"""Blue Candle; source: relics/BGBlueCandle.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGBlue Candle", (), active_effects=(
    Effect(EffectType.EXHAUST_CHOSEN_CARDS, 2, Target.SELF),
), active_uses_per_combat=1)
