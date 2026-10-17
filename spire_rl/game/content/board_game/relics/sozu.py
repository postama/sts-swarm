"""Sozu; source: relics/BGSozu.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGSozu", (), passive_effects=(
    Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),
), prevents_potion_obtain=True, usable_as_payment=False)
