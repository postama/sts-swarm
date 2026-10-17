"""Regal Pillow; source: relics/BGRegalPillow.java; rest patch: patches/RestOptionPatch.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGRegal Pillow", (
    TriggeredEffect(Trigger.CAMPFIRE_REST, 1.0, (
        Effect(EffectType.HEAL, 3, Target.SELF),
    )),
), usable_as_payment=True, price=6)
