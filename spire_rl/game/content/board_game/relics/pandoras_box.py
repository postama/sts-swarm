"""Pandora's Box; source: relics/BGPandorasBox.java.

The printed description says to discard after use; the mod leaves the relic
instance equipped after onEquip, as it also does for Astrolabe.
"""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGPandora's Box", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.TRANSFORM_MASTER_DECK_CARDS, 3, Target.SELF),
    )),
), consumed_on_equip=True, usable_as_payment=False)
