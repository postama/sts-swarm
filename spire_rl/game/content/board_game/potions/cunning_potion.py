"""Cunning Potion; source: potions/BGCunningPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..cards.shiv_surrogate import CARD as SHIV


POTION = PotionDefinition("BGCunningPotion", (
    Effect(EffectType.PLAY_VIRTUAL_ATTACK, 3, Target.CHOSEN_ENEMY, card=SHIV),
))
