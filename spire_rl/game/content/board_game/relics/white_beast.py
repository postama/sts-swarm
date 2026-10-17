"""White Beast Statue; source: relics/BGWhiteBeast.java.

The reward hook is in dungeons/AbstractBGDungeon.java.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGWhite Beast Statue", (
    TriggeredEffect(Trigger.COMBAT_REWARD, 1.0, (
        Effect(EffectType.GAIN_RANDOM_POTIONS, 1, Target.SELF),
    )),
), usable_as_payment=False)
