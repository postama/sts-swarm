"""Nirvana and upgrade; source: cards/BGPurple/BGNirvana.java."""

from ....definitions import (CardDefinition, CardKind, Effect, EffectType,
                             PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("NirvanaPower", (), (
    TriggeredEffect(Trigger.SCRY, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))


UPGRADED = CardDefinition("BGNirvana+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGNirvana", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
