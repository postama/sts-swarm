"""Burn status; source: cards/BGStatus/BGBurn.java.

The localization has an upgrade description, but the pinned Java upgrade()
body is commented out, so no upgraded Burn can be acquired.
"""

from ....definitions import CardDefinition, CardKind, CardTag, DamageKind, Effect, EffectType, Target

CARD = CardDefinition(
    "BGBurn", 0, (), playable=False, purge_on_exhaust=True,
    card_kind=CardKind.STATUS,
    tags=(CardTag.BOARD_GAME_STATUS,),
    end_turn_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
                             damage_kind=DamageKind.THORNS),),
)
