"""Augmenter; source: events/BGDrugDealer.java.

The printed two-card requirement guards the transform choice. The pinned mod
omits that UI check and notes its potential softlock in a source TODO. Each HP
cost resolves before its card picker opens.
"""

from ....definitions import (Effect, EffectType, EventDefinition,
                             EventOptionDefinition, Target)


EVENT = EventDefinition("BGDrug Dealer", (
    EventOptionDefinition("drink_vial", (
        Effect(EffectType.LOSE_HP, 1, Target.SELF),
    ), min_upgradable_cards=1, next_stage="choose_upgrade"),
    EventOptionDefinition("test_subject", (
        Effect(EffectType.LOSE_HP, 2, Target.SELF),
    ), min_transformable_cards=2, next_stage="choose_transform"),
    EventOptionDefinition("leave"),
    EventOptionDefinition("choose_upgrade", (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF),
    ), stage="choose_upgrade"),
    EventOptionDefinition("choose_transform", (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 2, Target.SELF),
    ), stage="choose_transform"),
))
