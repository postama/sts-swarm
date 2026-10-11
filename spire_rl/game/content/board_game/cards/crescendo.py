"""Crescendo and upgrade; source: cards/BGPurple/BGCrescendo.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


_ENTER_WRATH = Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                      stance=Stance.WRATH)

UPGRADED = CardDefinition("BGCrescendo+", 0, (
    _ENTER_WRATH,
    Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
), exhaust=True, retain=True, card_kind=CardKind.SKILL)

CARD = CardDefinition("BGCrescendo", 0, (_ENTER_WRATH,),
                      exhaust=True, retain=True, upgrade=UPGRADED,
                      card_kind=CardKind.SKILL)
