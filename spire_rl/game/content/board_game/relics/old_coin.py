"""Old Coin; source: relics/BGOldCoin.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGOld Coin", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_GOLD, 10, Target.SELF),
    )),
), usable_as_payment=False)
