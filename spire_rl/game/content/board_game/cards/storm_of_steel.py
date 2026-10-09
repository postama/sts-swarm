"""Storm of Steel; source: cards/BGGreen/BGStormOfSteel.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DISCARD_ANY_HAND, 99, Target.SELF),
        Effect(EffectType.GAIN_SHIV, bonus, Target.SELF, per_hand_discard=1),
    )


UPGRADED = CardDefinition("BGStormOfSteel+", 1, _effects(1), card_kind=CardKind.SKILL)
CARD = CardDefinition("BGStormOfSteel", 1, _effects(0), upgrade=UPGRADED,
                      card_kind=CardKind.SKILL)
