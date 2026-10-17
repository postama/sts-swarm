"""Astrolabe; source: relics/BGAstrolabe.java.

The board-game localization says to discard after use, although the mod's
onEquip method does not remove the relic instance.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGAstrolabe", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 3, Target.SELF),
    )),
), consumed_on_equip=True, usable_as_payment=False)
