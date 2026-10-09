"""Gremlin Nob Anger; source: powers/BGAngerPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGAnger", (), (
    TriggeredEffect(Trigger.SKILL_CARD_PLAYED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True),
))
