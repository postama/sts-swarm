"""Concentrate; source: cards/BGGreen/BGConcentrate.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


def _effects(bonus: int) -> tuple[Effect, ...]:
    return (
        Effect(EffectType.DISCARD_ANY_HAND, 99, Target.SELF),
        Effect(EffectType.GAIN_ENERGY, bonus, Target.SELF, per_hand_discard=1),
    )


UPGRADED = CardDefinition("BGConcentrate+", 0, _effects(1),
                          exhaust=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGConcentrate", 0, _effects(0), upgrade=UPGRADED,
                      exhaust=True, card_kind=CardKind.SKILL)
