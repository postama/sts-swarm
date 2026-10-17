"""Dead Branch; source: relics/BGDeadBranch.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGDead Branch", (), active_effects=(
    Effect(EffectType.DRAW_PER_EXHAUST_CARD, 1, Target.SELF),
), active_uses_per_combat=1, usable_as_payment=True, price=9)
