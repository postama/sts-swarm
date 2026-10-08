"""Invincible HP-loss cap; source: powers/BGInvinciblePlayerPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGIntangible", (
    Effect(EffectType.SET_HP_LOSS_CAP, 1, Target.SELF),
), (TriggeredEffect(Trigger.TURN_START, 1.0, (
    Effect(EffectType.CLEAR_HP_LOSS_CAP, 0, Target.SELF),
)),), max_stacks=1)
