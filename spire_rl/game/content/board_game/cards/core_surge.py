"""Core Surge; source: cards/BGBlue/BGCoreSurge.java.

The mod's executable action clears the acting player's Weak and Vulnerable
before recalculating damage. Its localization says any/all players, but that
multi-player targeting is absent from the source action and this simulator.
"""

from ....definitions import CardDefinition, Effect, EffectType, Target


def _effects(damage: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.CLEAR_WEAK, 0, Target.PLAYER),
        Effect(EffectType.CLEAR_VULNERABLE, 0, Target.PLAYER),
        Effect(EffectType.DEAL_DAMAGE, damage, Target.ENEMY),
    )


UPGRADED = CardDefinition("BGCoreSurge+", 1, _effects(4), retain=True)
CARD = CardDefinition("BGCoreSurge", 1, _effects(3), retain=True, upgrade=UPGRADED)
