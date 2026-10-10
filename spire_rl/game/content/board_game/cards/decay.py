"""Decay curse; source: cards/BGCurse/BGDecay.java."""

from ....definitions import CardDefinition, CardKind, DamageKind, Effect, EffectType, Target


CARD = CardDefinition("BGDecay", 0, (), playable=False,
                      card_kind=CardKind.CURSE, end_turn_effects=(
    Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER,
           damage_kind=DamageKind.THORNS),
))
