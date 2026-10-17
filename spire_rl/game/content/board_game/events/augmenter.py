"""Augmenter; source: events/BGDrugDealer.java.

The printed two-card requirement guards the transform choice. The pinned mod
omits that UI check and notes its potential softlock in a source TODO.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGDrug Dealer", (
    EventOptionDefinition("drink_vial", (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    )),
    EventOptionDefinition("test_subject", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2, Target.SELF),
    ), min_transformable_cards=2),
    EventOptionDefinition("leave"),
))
