"""A Thousand Cuts; source: powers/BGAThousandCutsPower.java.

The source damages a chosen row; the current simulator has one enemy, so its
area target reaches that enemy.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BoardGame:BGAThousandCutsPower", (), (
    TriggeredEffect(
        Trigger.DRAW_PILE_SHUFFLED, 1.0,
        (Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
                damage_kind=DamageKind.THORNS),),
        scale_with_power_stacks=True,
    ),
))
