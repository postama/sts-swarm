"""Facing Spear choice; source: cards/BGColorless/BGShieldSpear_Spear.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGShieldSpear_Spear", 0, (
    Effect(EffectType.RESOLVE_FACING_EFFECTS, 0, Target.SELF),
), exhaust=True, playable=False, card_kind=CardKind.STATUS)
