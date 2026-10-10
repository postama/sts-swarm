"""Madness cost waiver; source: powers/BGFreeCardPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition("BGFreeCardPower", (
    Effect(EffectType.GRANT_NEXT_CARD_FREE, 1, Target.SELF),
), max_stacks=1, expires_after_end_turn=True)
