"""Havoc and upgrade; source: cards/BGRed/BGHavoc.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target


EFFECTS = (Effect(EffectType.DRAW_AND_QUEUE_PLAY, 1, Target.SELF,
                  exhaust_queued_played=True),)


UPGRADED = CardDefinition("BGHavoc+", 0, EFFECTS, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGHavoc", 1, EFFECTS, card_kind=CardKind.SKILL,
                      upgrade=UPGRADED)
