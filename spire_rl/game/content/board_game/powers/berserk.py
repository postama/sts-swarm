"""Exhaust-triggered Berserk; source: powers/BGBerserkPower.java.

The printed power chooses one row; pinned Java damages all enemies.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGBerserk", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True),
))
