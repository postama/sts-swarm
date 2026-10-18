"""Note for Yourself; source: events/BGANoteForYourself.java.

Choose one of the three other character colors for a three-card reward.
Choosing Defect also grants Prismatic Shard before the reward is offered.
The source's old store-and-swap-card code is commented out and inactive.
"""

from ....definitions import (BoardGameClass, Effect, EffectType,
                             EventDefinition, EventOptionDefinition, Target)
from ..relics import PRISMATIC_SHARD


def _color_option(color: BoardGameClass) -> EventOptionDefinition:
    effects = (
        *((Effect(EffectType.GAIN_SPECIFIC_RELIC, 1, Target.SELF,
                  relic=PRISMATIC_SHARD),) if color == BoardGameClass.DEFECT else ()),
        Effect(EffectType.OFFER_NORMAL_CARD_CHOICE, 3, Target.SELF,
               reward_character=color),
    )
    return EventOptionDefinition(color.name.lower(), effects, stage="color",
                                 excluded_character=color)


EVENT = EventDefinition("BGANoteForYourself", (
    EventOptionDefinition("continue", next_stage="color"),
    *(_color_option(color) for color in BoardGameClass),
))
