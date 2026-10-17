"""Dolly's Mirror; source: relics/BGDollysMirror.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)
from ..powers import TRIGGER_ANY_DIE_ABILITY


_WILDCARD = Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                   power=TRIGGER_ANY_DIE_ABILITY)

RELIC = RelicDefinition("BGDollysMirror", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=TRIGGER_ANY_DIE_ABILITY,
               min_enemy_roll=1, max_enemy_roll=1),
    )),
), die_ability_effects=(_WILDCARD,), usable_as_payment=True, price=7)
