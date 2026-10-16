"""Attacking Fungi watcher; source: powers/BGVulnerableWatchPlayerPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGVulnerableWatchPlayer", (), (
    TriggeredEffect(Trigger.ENEMY_TURN, 1.0, (
        Effect(EffectType.REDUCE_VULNERABLE, 1, Target.PLAYER,
               requires_enemy_attacking=True),
    )),
), max_stacks=1, enemy_turn_ends_to_expire=1)
