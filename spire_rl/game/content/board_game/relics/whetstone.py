"""Whetstone; source: relics/BGWhetstone.java."""

from ....definitions import (CardKind, CardTag, Effect, EffectType,
                             RelicDefinition, Target)


RELIC = RelicDefinition(
    "BGWhetstone", (),
    run_active_effects=(
        Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
               required_card_tag=CardTag.STARTER_STRIKE),
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF,
               required_card_kind=CardKind.ATTACK),
    ),
    consumed_on_run_activation=True,
    usable_as_payment=True,
    price=7,
)
