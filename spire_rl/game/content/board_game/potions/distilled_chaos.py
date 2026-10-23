"""Distilled Chaos; source: potions/BGDistilledChaos.java.

The pinned mod asks for the entire play order up front but marks that as a
timing TODO. The simulator chooses each next card after the prior card resolves.
"""

from ....definitions import Effect, EffectType, PotionDefinition, Target


POTION = PotionDefinition("BGDistilledChaos", (
    Effect(EffectType.DRAW_AND_QUEUE_PLAY, 3, Target.SELF),
))
