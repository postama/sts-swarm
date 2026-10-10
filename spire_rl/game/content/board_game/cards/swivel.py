"""Swivel and upgrade; source: cards/BGPurple/BGSwivel.java.

The upgraded localization allows its Block to target any player. In solo combat,
that target resolves to the player.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.free_attack import POWER as FREE_ATTACK


def _effects(block: int, target: Target) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, target),
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=FREE_ATTACK),
    )


UPGRADED = CardDefinition("BGSwivel+", 2, _effects(3, Target.ANY_PLAYER),
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGSwivel", 2, _effects(2, Target.SELF),
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
