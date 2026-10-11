"""Tranquility and upgrade; source: cards/BGPurple/BGTranquility.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Stance, Target


_EFFECTS = (Effect(EffectType.CHANGE_STANCE, 0, Target.SELF,
                   stance=Stance.CALM),)

UPGRADED = CardDefinition("BGTranquility+", 0, _EFFECTS,
                          exhaust=True, retain=True, card_kind=CardKind.SKILL)
CARD = CardDefinition("BGTranquility", 1, _EFFECTS,
                      exhaust=True, retain=True, upgrade=UPGRADED,
                      card_kind=CardKind.SKILL)
