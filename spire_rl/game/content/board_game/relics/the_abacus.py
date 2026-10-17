"""The Abacus; source: relics/BGTheAbacus.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGTheAbacus", (), active_effects=(
    Effect(EffectType.ADJUST_DIE_UP, 1, Target.SELF),
), active_uses_per_combat=1, usable_as_payment=True, price=6)
