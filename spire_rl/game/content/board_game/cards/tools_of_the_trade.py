"""Tools of the Trade; source: cards/BGGreen/BGToolsOfTheTrade.java.

The mod applies the base game's ToolsOfTheTradePower. Its turn-start draw and
discard choice is represented here because that power has no separate mod source.
"""

from ....definitions import (CardDefinition, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition(
    "ToolsOfTheTrade", (),
    (TriggeredEffect(
        Trigger.TURN_START_AFTER_DRAW, 1.0,
        (Effect(EffectType.DRAW_THEN_DISCARD_CHOICE, 1, Target.SELF),),
        scale_with_power_stacks=True,
    ),),
)

_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),)

UPGRADED = CardDefinition("BGToolsOfTheTrade+", 0, _EFFECTS, power=True)
CARD = CardDefinition("BGToolsOfTheTrade", 1, _EFFECTS, power=True,
                      upgrade=UPGRADED)
