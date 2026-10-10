"""Recycle and upgrade; source: cards/BGBlue/BGRecycle.java.

The mod delegates the effect to the base game's RecycleAction; its board-game
localization specifies Energy equal to the exhausted card's current cost and
doubling Energy for an X-cost card.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (
    Effect(EffectType.EXHAUST_CHOSEN_CARD_FOR_COST_ENERGY, 1, Target.SELF,
           min_chosen_cards=1),
)

UPGRADED = CardDefinition("BGRecycle+", 0, _EFFECTS)
CARD = CardDefinition("BGRecycle", 1, _EFFECTS, upgrade=UPGRADED)
