"""Wildcard; source: powers/BGTriggerAnyDieAbilityPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGTriggerAnyDieAbilityPower", (
    Effect(EffectType.GRANT_DIE_COPY_ANY, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.DIE_COPY_USED, 1.0, (
        Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF),
    )),
    TriggeredEffect(Trigger.DIE_COPY_DECLINED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.CLEAR_DIE_COPY_ANY, 0, Target.SELF),
    )),
), max_stacks=1)
