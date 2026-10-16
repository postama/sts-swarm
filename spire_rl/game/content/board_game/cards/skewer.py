"""Skewer and upgrade; source: cards/BGGreen/BGSkewer.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSkewer+", -1, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY,
           x_repeat_per_energy=1, zero_hit_attack_status=True),
))
CARD = CardDefinition("BGSkewer", -1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY,
           x_repeat_per_energy=1, x_bonus_repeats=1),
), upgrade=UPGRADED)
