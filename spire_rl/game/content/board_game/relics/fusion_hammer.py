"""Fusion Hammer; source: relics/BGFusionHammer.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGFusion Hammer", (), passive_effects=(
    Effect(EffectType.GAIN_ENERGY_PER_TURN, 1, Target.SELF),
), prevents_campfire_smith=True, usable_as_payment=False)
