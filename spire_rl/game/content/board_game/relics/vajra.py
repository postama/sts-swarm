"""Vajra; source: relics/BGVajra.java, actions/GainTemporaryStrengthIfNotCappedAction.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGVajra", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF,
               min_enemy_roll=2, max_enemy_roll=2),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),),
    die_two_compatible=True, usable_as_payment=True, price=7)
