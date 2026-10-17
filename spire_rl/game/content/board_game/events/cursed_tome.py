"""Cursed Tome; source: events/BGCursedTome.java.

The pinned mod's three initial choices give a Curse and rare card offer,
lose 2 HP for a direct rare card, or lose 1 HP for a normal card pack.
Its older page-by-page and book reward code is unreachable.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGCursed Tome", (
    EventOptionDefinition("curse_and_rare_offer", (
        Effect(EffectType.GAIN_RANDOM_CURSES, 1, Target.SELF),
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 3, Target.SELF),
    )),
    EventOptionDefinition("rare_card", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.GAIN_RANDOM_RARE_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("normal_pack", (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 1, Target.SELF),
    )),
))
