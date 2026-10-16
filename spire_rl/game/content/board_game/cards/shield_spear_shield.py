"""Facing Shield choice; source: cards/BGColorless/BGShieldSpear_Shield.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


CARD = CardDefinition("BGShieldSpear_Shield", 0, (
    Effect(EffectType.RESOLVE_FACING_EFFECTS, 1, Target.SELF),
), exhaust=True, playable=False, card_kind=CardKind.STATUS)
