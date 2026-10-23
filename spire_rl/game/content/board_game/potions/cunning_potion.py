"""Cunning Potion; source: potions/BGCunningPotion.java.

Its printed text treats each hit as a separate 0-cost Attack, so reactions such
as Curl Up resolve after each Shiv. The pinned mod's Curl Up TODO describes its
action-queue timing, not an unresolved board-game rule.
"""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..cards.shiv_surrogate import CARD as SHIV


POTION = PotionDefinition("BGCunningPotion", (
    Effect(EffectType.PLAY_VIRTUAL_ATTACK, 3, Target.CHOSEN_ENEMY, card=SHIV),
))
