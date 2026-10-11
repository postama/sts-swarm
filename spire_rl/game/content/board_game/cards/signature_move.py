"""Signature Move and upgrade; source: cards/BGPurple/BGSignatureMove.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


UPGRADED = CardDefinition("BGSignatureMove+", 2, (
    Effect(EffectType.DEAL_DAMAGE, 8, Target.ENEMY),
), requires_no_other_attacks=True)

CARD = CardDefinition("BGSignatureMove", 2, (
    Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),
), requires_no_other_attacks=True, upgrade=UPGRADED)
