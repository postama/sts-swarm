"""Ink Bottle; source: relics/BGInkBottle.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGInkBottle", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF,
               min_enemy_roll=5, max_enemy_roll=6),
    )),
), die_ability_effects=(Effect(EffectType.DRAW_CARDS, 1, Target.SELF),), usable_as_payment=True, price=6)
