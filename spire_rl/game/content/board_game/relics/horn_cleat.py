"""Horn Cleat; source: relics/BGHornCleat.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGHornCleat", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF,
               min_enemy_roll=1, max_enemy_roll=2),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),),
    die_two_compatible=True, usable_as_payment=True, price=6)
