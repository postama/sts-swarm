"""Swivel cost waiver; source: powers/BGFreeAttackPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGFreeAttackPower", (
    Effect(EffectType.GRANT_NEXT_ATTACK_FREE, 1, Target.SELF),
), max_stacks=1, expires_after_end_turn=True)
