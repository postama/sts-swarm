"""Burst; source: powers/BGBurstPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BoardGame:BGBurstPower", (
    Effect(EffectType.GRANT_SKILL_REPLAY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.END_TURN, 1.0, (
        Effect(EffectType.CLEAR_SKILL_REPLAY, 0, Target.SELF),
    )),
))
