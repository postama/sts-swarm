"""Liquid Memories; source: potions/BGLiquidMemories.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition(
    "BGLiquidMemories",
    (Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND, 1, Target.SELF,
            make_moved_card_free=True),),
)
