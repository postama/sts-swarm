"""Tungsten Rod solo effect; source: relics/BGTungstenRod.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGTungstenRod", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 3, Target.SELF,
               min_enemy_roll=5, max_enemy_roll=5),
    )),
), die_ability_effects=(Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),), usable_as_payment=True, price=8)
