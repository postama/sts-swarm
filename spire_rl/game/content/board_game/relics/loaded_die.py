"""Loaded Die; source: relics/BGTheDieRelic.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..powers import TRIGGER_ANY_DIE_ABILITY


RELIC = RelicDefinition("BoardGame:BGTheDieRelic", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               min_enemy_roll=4, max_enemy_roll=5),
    )),
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=TRIGGER_ANY_DIE_ABILITY,
               min_enemy_roll=6, max_enemy_roll=6),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),), usable_as_payment=False)
