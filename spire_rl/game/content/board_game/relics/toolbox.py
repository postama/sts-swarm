"""Toolbox; source: relics/BGToolbox.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGToolbox", (), active_effects=(
    Effect(EffectType.ADJUST_DIE_DOWN, 1, Target.SELF),
), active_uses_per_combat=1, usable_as_payment=True, price=7)
