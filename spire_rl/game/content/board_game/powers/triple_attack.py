"""Blasphemy triple Attack; source: powers/BGTripleAttackPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGTripleAttackPower", (
    Effect(EffectType.GRANT_ATTACK_TRIPLE, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_ATTACK_TRIPLE, 0, Target.SELF),
    )),
))
