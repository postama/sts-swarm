"""Cunning Potion; source: potions/BGCunningPotion.java.

The source leaves Curl Up timing across the three virtual Shivs unresolved;
see known_gameplay_gaps.json.
"""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..cards.shiv_surrogate import CARD as SHIV


POTION = PotionDefinition("BGCunningPotion", (
    Effect(EffectType.PLAY_VIRTUAL_ATTACK, 3, Target.CHOSEN_ENEMY, card=SHIV),
))
