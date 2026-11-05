"""Panacea and upgrade; source: cards/BGColorless/BGPanacea.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

def _effects(target: Target) -> tuple[Effect, ...]:
    return (Effect(EffectType.CLEAR_WEAK, 0, target),
            Effect(EffectType.CLEAR_VULNERABLE, 0, target))

UPGRADED = CardDefinition("BGPanacea+", 0, _effects(Target.ALL_PLAYERS),
                          exhaust=True, retain=True)
CARD = CardDefinition("BGPanacea", 0, _effects(Target.ANY_PLAYER), exhaust=True, retain=True,
                      upgrade=UPGRADED)
