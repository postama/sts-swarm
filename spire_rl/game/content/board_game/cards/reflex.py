"""Reflex; source: cards/BGGreen/BGReflex.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGReflex+", 0, (), playable=False,
                          on_manual_discard_effects=(
                              Effect(EffectType.DRAW_CARDS, 3, Target.SELF),
                          ), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGReflex", 0, (), playable=False,
                      on_manual_discard_effects=(
                          Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
                      ), upgrade=UPGRADED, card_kind=CardKind.SKILL)
