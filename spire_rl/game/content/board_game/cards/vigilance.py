"""Vigilance and upgrade; source: cards/BGPurple/BGVigilance.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, block, Target.SELF),
        Effect(EffectType.CHANGE_STANCE, 0, Target.SELF, stance=Stance.CALM),
    )


UPGRADED = CardDefinition("BGVigilance+", 2, _effects(3), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGVigilance", 2, _effects(2),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
