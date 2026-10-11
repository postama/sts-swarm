"""Mental Fortress; source: cards/BGPurple/BGMentalFortress.java."""

from ....definitions import (CardDefinition, CardKind, Effect, EffectType,
                             PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("MentalFortressPower", (), (
    TriggeredEffect(Trigger.STANCE_CHANGED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))


UPGRADED = CardDefinition("BGMentalFortress+", 1, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=POWER),
), power=True, card_kind=CardKind.POWER)

CARD = CardDefinition("BGMentalFortress", 1, (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),
), upgrade=UPGRADED, power=True, card_kind=CardKind.POWER)
