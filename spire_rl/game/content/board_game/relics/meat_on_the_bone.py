"""Meat on the Bone; source: relics/BGMeatOnTheBone.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGMeat on the Bone", (
    TriggeredEffect(Trigger.PRE_VICTORY, 1.0, (
        Effect(EffectType.HEAL_TO_HP, 4, Target.SELF),
    ), max_player_hp_exclusive=4),
), usable_as_payment=True, price=8)
