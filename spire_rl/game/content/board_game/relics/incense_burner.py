"""Incense Burner; source: relics/BGIncenseBurner.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..powers import INVINCIBLE_PLAYER


RELIC = RelicDefinition("BGIncense Burner", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=INVINCIBLE_PLAYER,
               min_enemy_roll=6, max_enemy_roll=6),
    )),
), die_ability_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=INVINCIBLE_PLAYER),
), usable_as_payment=True, price=11)
