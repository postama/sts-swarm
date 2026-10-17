"""Holy Water; source: relics/BGHolyWater.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGHolyWater", (), active_effects=(
    Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),
), active_uses_per_combat=2, usable_as_payment=False)
