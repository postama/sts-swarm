"""Oddly Smooth Stone; source: relics/BGOddlySmoothStone.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGOddly Smooth Stone", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               min_enemy_roll=4, max_enemy_roll=4),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),), usable_as_payment=True, price=7)
