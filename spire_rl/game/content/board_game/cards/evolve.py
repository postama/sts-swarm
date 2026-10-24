"""Evolve and upgrade; source: cards/BGRed/BGEvolve.java.

The mod applies the video game's EvolvePower. Its draw trigger is represented
here because this source has no separate mod power class.
"""

from ....definitions import (CardDefinition, CardKind, CardTag, Effect, EffectType,
                             PowerDefinition, Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("Evolve", (), (
    TriggeredEffect(Trigger.CARD_DRAW, 1.0,
                    (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),),
                    scale_with_power_stacks=True,
                    defer_to_action_end=True,
                    drawn_card_tags=(CardTag.BOARD_GAME_STATUS,)),
))

EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),)

UPGRADED = CardDefinition("BGEvolve+", 0, EFFECTS,
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGEvolve", 1, EFFECTS,
                      power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
