"""Envenom; source: cards/BGGreen/BGEnvenom.java."""

from ....definitions import CardDefinition, CardKind, Effect, EffectType, Target
from ..powers.envenom import POWER as ENVENOM


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ENVENOM),)

UPGRADED = CardDefinition("BGEnvenom+", 2, _EFFECTS,
                          power=True, card_kind=CardKind.POWER)
CARD = CardDefinition("BGEnvenom", 3, _EFFECTS, upgrade=UPGRADED,
                      power=True, card_kind=CardKind.POWER)
