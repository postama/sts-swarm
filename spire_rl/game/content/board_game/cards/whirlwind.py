"""Whirlwind and upgrade; source: cards/BGRed/BGWhirlwind.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGWhirlwind+", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
           x_repeat_per_energy=1, x_bonus_repeats=1),
))
CARD = CardDefinition("BGWhirlwind", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW, x_repeat_per_energy=1),
), upgrade=UPGRADED)
