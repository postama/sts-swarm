"""Nilry's restricted copy; source: powers/BGTrigger2DieAbilityPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGTrigger2DieAbilityPower", (
    Effect(EffectType.GRANT_DIE_COPY_TWO, 1, Target.SELF),
), (
    TriggeredEffect(Trigger.DIE_COPY_TWO_USED, 1.0, (
        Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF),
    )),
    TriggeredEffect(Trigger.DIE_COPY_TWO_DECLINED, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.CLEAR_DIE_COPY_TWO, 0, Target.SELF),
    )),
), max_stacks=1)
