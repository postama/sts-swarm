"""Gambler's Brew; source: potions/BGGamblersBrew.java, ui/PotionButton.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGGamblersBrew", (
    Effect(EffectType.SELECT_DIE_ROLL, 6, Target.SELF),
))
