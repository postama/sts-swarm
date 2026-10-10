"""Heatsinks and upgrade; source: cards/BGBlue/BGHeatsinks.java.

The mod applies the video game's HeatsinkPower, represented here because this
source has no separate mod power class.
"""

from ....definitions import (CardDefinition, CardKind, Effect, EffectType,
                             PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("Heatsink", (), (
    TriggeredEffect(Trigger.POWER_CARD_PLAYED, 1.0,
                    (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),),
                    scale_with_power_stacks=True,
                    defer_to_action_end=True),
))


def _effects(draw: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, draw, Target.SELF, power=POWER),)


UPGRADED = CardDefinition("BGHeatsinks+", 1, _effects(3),
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGHeatsinks", 1, _effects(2),
                      power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
