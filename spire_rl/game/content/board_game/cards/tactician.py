"""Tactician; source: cards/BGGreen/BGTactician.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


UPGRADED = CardDefinition("BGTactician+", 0, (), playable=False,
                          on_manual_discard_effects=(
                              Effect(EffectType.EXHAUST_SELF_FROM_DISCARD, 0, Target.SELF),
                              Effect(EffectType.GAIN_ENERGY, 3, Target.SELF),
                          ), card_kind=CardKind.SKILL)

CARD = CardDefinition("BGTactician", 0, (), playable=False,
                      on_manual_discard_effects=(
                          Effect(EffectType.EXHAUST_SELF_FROM_DISCARD, 0, Target.SELF),
                          Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),
                      ), upgrade=UPGRADED, card_kind=CardKind.SKILL)
