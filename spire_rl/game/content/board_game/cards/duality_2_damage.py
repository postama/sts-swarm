"""Duality's fixed damage choice. Source: cards/BGColorless/BGDuality2Damage.java."""

from ....definitions import (CardDefinition, CardKind, DamageKind, Effect,
                             EffectType, Target)


CARD = CardDefinition("BGDuality2Damage", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
           damage_kind=DamageKind.THORNS),
), playable=False, card_kind=CardKind.STATUS)
