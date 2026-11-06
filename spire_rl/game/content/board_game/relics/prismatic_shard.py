"""Prismatic Shard; source: relics/BGPrismaticShard.java.

The mod raises a non-Defect character's Orb capacity to at least two on equip.
Defect is excluded even when its current capacity is below two.
"""

from ....definitions import (BoardGameClass, Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


_MINIMUM_SLOTS = Effect(EffectType.ENSURE_MIN_ORB_SLOTS, 2, Target.SELF,
                        excludes_character=BoardGameClass.DEFECT)

RELIC = RelicDefinition("BGPrismaticShard", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (_MINIMUM_SLOTS,)),
), passive_effects=(_MINIMUM_SLOTS,), usable_as_payment=False)
