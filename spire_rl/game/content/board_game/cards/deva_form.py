"""Deva Form and upgrade; source: cards/BGPurple/BGDevaForm.java, powers/BGDevaFormPower.java."""

from ....definitions import (CardDefinition, CardKind, Effect, EffectType,
                             PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGDevaFormPower", (), (
    TriggeredEffect(Trigger.TURN_START, 1.0, (
        Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))


UPGRADED = CardDefinition("BGDevaForm+", 2, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGDevaForm", 2, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
