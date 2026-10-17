"""Nilry's Codex; source: relics/BGNilrysCodex.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..powers import TRIGGER_TWO_DIE_ABILITY


RELIC = RelicDefinition("BGNilry's Codex", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF,
               min_enemy_roll=2, max_enemy_roll=2),
    )),
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=TRIGGER_TWO_DIE_ABILITY,
               min_enemy_roll=4, max_enemy_roll=4),
    )),
), die_ability_effects=(Effect(EffectType.DRAW_CARDS, 1, Target.SELF),),
    die_two_compatible=True, usable_as_payment=True, price=7)
