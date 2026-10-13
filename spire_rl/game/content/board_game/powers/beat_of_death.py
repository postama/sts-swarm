"""Heart's Beat of Death; source: powers/BGBeatOfDeathPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGBeatOfDeathPower", (), (
    TriggeredEffect(Trigger.ENEMY_TURN, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True),
), max_stacks=3)
