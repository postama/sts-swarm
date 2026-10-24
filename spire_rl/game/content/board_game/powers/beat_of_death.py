"""Heart's Beat of Death; source: powers/BGBeatOfDeathPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


def make_beat_of_death(*, hard: bool = False) -> PowerDefinition:
    return PowerDefinition("BGBeatOfDeathPower", (), (
        TriggeredEffect(Trigger.ENEMY_TURN, 1.0, (
            Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_PLAYERS,
                   damage_kind=DamageKind.THORNS),
        ), scale_with_power_stacks=True),
    ), max_stacks=5 if hard else 3)


POWER = make_beat_of_death()
HARD_POWER = make_beat_of_death(hard=True)
