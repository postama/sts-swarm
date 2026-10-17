"""Gambling Chip; source: relics/BGGamblingChip.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGGambling Chip", (), active_effects=(
    Effect(EffectType.REROLL_DIE, 0, Target.SELF),
), active_uses_per_combat=1, usable_as_payment=True, price=6)
