"""Sundial; source: relics/BGSundial.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGSundial", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_ENERGY, 2, Target.SELF,
               min_enemy_roll=2, max_enemy_roll=2),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),),
    die_two_compatible=True, usable_as_payment=True, price=8)
