"""Doppelganger; source: cards/BGGreen/BGDoppelganger.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


_COPY = Effect(EffectType.PLAY_COPY_LAST_CARD_AT_X_COST, 1, Target.SELF)

UPGRADED = CardDefinition("BGDoppelganger+", -1, (_COPY,),
                          card_kind=CardKind.SKILL)
CARD = CardDefinition("BGDoppelganger", -1, (_COPY,), exhaust=True,
                      card_kind=CardKind.SKILL, upgrade=UPGRADED)
