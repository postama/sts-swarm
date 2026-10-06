"""Panacea and upgrade; source: cards/BGColorless/BGPanacea.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (
    Effect(EffectType.CLEAR_WEAK, 0, Target.PLAYER),
    Effect(EffectType.CLEAR_VULNERABLE, 0, Target.PLAYER),
)

UPGRADED = CardDefinition("BGPanacea+", 0, _EFFECTS, exhaust=True, retain=True)
CARD = CardDefinition("BGPanacea", 0, _EFFECTS, exhaust=True, retain=True,
                      upgrade=UPGRADED)
