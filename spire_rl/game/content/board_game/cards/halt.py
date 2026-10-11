"""Halt and upgrade; source: cards/BGPurple/BGHalt.java and actions/BGHaltAction.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


def _effects(wrath_bonus: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, wrath_bonus, Target.SELF,
               requires_stance=Stance.WRATH),
    )


UPGRADED = CardDefinition("BGHalt+", 0, _effects(2), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGHalt", 0, _effects(1),
                      upgrade=UPGRADED, card_kind=CardKind.SKILL)
