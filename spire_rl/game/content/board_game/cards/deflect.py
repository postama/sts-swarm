"""Deflect; source: cards/BGGreen/BGDeflect.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(base_block: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.GAIN_BLOCK, base_block, Target.SELF),
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, min_shivs=1),
    )


UPGRADED = CardDefinition("BGDeflect+", 0, _effects(2), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGDeflect", 0, _effects(1), upgrade=UPGRADED,
                      card_kind=CardKind.SKILL)
