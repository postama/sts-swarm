"""Red Mask; source: relics/BGRedMask.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGRedMask", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY,
               min_enemy_roll=5, max_enemy_roll=6),
    )),
), die_ability_effects=(Effect(EffectType.APPLY_WEAK, 1, Target.CHOSEN_ENEMY),),
    usable_as_payment=True, price=7)
