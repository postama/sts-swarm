"""Ectoplasm; source: relics/BGEctoplasm.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGEctoplasm", (), passive_effects=(
    Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),
    Effect(EffectType.PREVENT_GOLD_GAIN, 0, Target.SELF),
), usable_as_payment=False)
