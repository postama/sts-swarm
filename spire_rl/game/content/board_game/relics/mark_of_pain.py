"""Mark of Pain; source: relics/BGMarkOfPain.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGMarkOfPain", (), passive_effects=(
    Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),
    Effect(EffectType.SET_MAX_HP, 6, Target.SELF),
), usable_as_payment=False)
