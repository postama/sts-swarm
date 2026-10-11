"""Golden Eye's once-per-combat Scry; source: relics/BGGoldenEye.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGGoldenEye", (), active_effects=(
    Effect(EffectType.SCRY, 3, Target.SELF),
), active_uses_per_combat=1)
