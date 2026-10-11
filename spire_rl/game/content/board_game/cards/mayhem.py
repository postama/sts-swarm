"""Mayhem and upgrade; source: cards/BGColorless/BGMayhem.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.mayhem import POWER


EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=POWER),)


UPGRADED = CardDefinition("BGMayhem+", 1, EFFECTS,
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGMayhem", 2, EFFECTS,
                      power=True, card_kind=CardKind.POWER, upgrade=UPGRADED)
