"""Painful Stabs; source: powers/BGPainfulStabsPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect
from ..cards.dazed import CARD as DAZED


POWER = PowerDefinition("BGPainful Stabs", (), (
    TriggeredEffect(Trigger.ENEMY_HP_DAMAGE_DEALT, 1.0, (
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.PLAYER, card=DAZED),
    )),
))
