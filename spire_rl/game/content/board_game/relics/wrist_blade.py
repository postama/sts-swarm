"""Wrist Blade; source: relics/BGWristBlade.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGWristBlade", (), passive_effects=(
    Effect(EffectType.GAIN_ZERO_COST_ATTACK_DAMAGE_BONUS, 1, Target.SELF),
), usable_as_payment=False)
