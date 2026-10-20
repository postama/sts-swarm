"""Old Coin; source: relics/BGOldCoin.java and its printed localization.

The pinned Java gains Gold but has a TODO for discarding the relic after equip;
the board-game text explicitly instructs that discard and a redraw when offered
at The Merchant or The Courier.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGOld Coin", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_GOLD, 10, Target.SELF),
    )),
), consumed_on_equip=True, redraw_when_offered_for_purchase=True,
    usable_as_payment=False)
