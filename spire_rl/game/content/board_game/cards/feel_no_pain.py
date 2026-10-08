"""Feel No Pain and upgrade; source: cards/BGRed/BGFeelNoPain.java."""

from ....definitions import (CardDefinition, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("Feel No Pain", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    ), scale_with_power_stacks=True),
))
_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),)

UPGRADED = CardDefinition("BGFeel No Pain+", 0, _EFFECTS, power=True)
CARD = CardDefinition("BGFeel No Pain", 1, _EFFECTS,
                      upgrade=UPGRADED, power=True)
