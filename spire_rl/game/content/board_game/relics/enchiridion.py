"""Enchiridion; source: relics/BGEnchiridion.java and English relic text.

Use immediately: preview five physical rare cards, choose one for the master
deck, remove its reward-deck copy, and discard the relic.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGEnchiridion", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_RARE_CARD_CHOICE, 5, Target.SELF,
               must_choose=True),
    )),
), consumed_on_equip=True, usable_as_payment=False)
