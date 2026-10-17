"""Happy Flower; source: relics/BGHappyFlower.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGHappy Flower", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_ENERGY, 1, Target.SELF,
               min_enemy_roll=3, max_enemy_roll=4),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),), usable_as_payment=True, price=6)
