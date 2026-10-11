"""Distilled Chaos; source: potions/BGDistilledChaos.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGDistilledChaos", (
    Effect(EffectType.DRAW_AND_QUEUE_PLAY, 3, Target.SELF),
))
