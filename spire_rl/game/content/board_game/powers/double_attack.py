"""Double Attack; source: powers/BGDoubleAttackPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGDouble Attack", (
    Effect(EffectType.GRANT_ATTACK_REPLAY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_ATTACK_REPLAY, 0, Target.SELF),
    )),
))
