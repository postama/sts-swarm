"""Burn status; source: cards/BGStatus/BGBurn.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

CARD = CardDefinition(
    "BGBurn", 0, (), playable=False, purge_on_exhaust=True,
    end_turn_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),),
)
