"""Shockwave and upgrade; source: cards/BGRed/BGShockwave.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(weak: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.APPLY_VULNERABLE, 1, Target.ALL_ENEMIES),
        Effect(EffectType.APPLY_WEAK, weak, Target.ALL_ENEMIES),
    )


UPGRADED = CardDefinition("BGShockwave+", 2, _effects(2), exhaust=True)
CARD = CardDefinition("BGShockwave", 2, _effects(1), exhaust=True, upgrade=UPGRADED)
