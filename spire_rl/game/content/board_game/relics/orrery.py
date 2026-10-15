"""Orrery; source: relics/BGOrrery.java and English relic localization.

The board-game text grants four card packs. The mod's onEquip loop currently
creates three rewards, so the definition follows the stated card behavior.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGOrrery", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 4, Target.SELF),
    )),
), consumed_on_equip=True, usable_as_payment=False)
