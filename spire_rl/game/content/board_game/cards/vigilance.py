"""Vigilance and upgrade; source: cards/BGPurple/BGVigilance.java.

The printed Block target is any player; the pinned mod marks it as a TODO.
"""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.ANY_PLAYER),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM),
    )


UPGRADED = CardDefinition("BGVigilance+", 2, _effects(3), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGVigilance", 2, _effects(2),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
