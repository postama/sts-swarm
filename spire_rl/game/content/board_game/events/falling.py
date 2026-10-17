"""Falling; source: events/BGFalling.java.

The source shuffles the master deck and displays up to three card instances.
Its skill, power, and attack labels refer to sample positions 2, 1, and 0,
even when those cards have different kinds. One displayed card is lost.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


_REMOVE = Effect(EffectType.REMOVE_REVEALED_MASTER_DECK_CARD, 1, Target.SELF)

EVENT = EventDefinition("BGFalling", (
    EventOptionDefinition("lose_third", (_REMOVE,), revealed_card_slot=2),
    EventOptionDefinition("lose_second", (_REMOVE,), revealed_card_slot=1),
    EventOptionDefinition("lose_first", (_REMOVE,), revealed_card_slot=0),
    EventOptionDefinition("leave", only_if_no_revealed_cards=True),
), reveal_master_deck_cards=3)
