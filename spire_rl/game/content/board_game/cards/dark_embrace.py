"""Dark Embrace and upgrade; source: cards/BGRed/BGDarkEmbrace.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.dark_embrace import POWER as DARK_EMBRACE


_EFFECTS = (Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DARK_EMBRACE),)

UPGRADED = CardDefinition("BGDark Embrace+", 1, _EFFECTS, power=True)
CARD = CardDefinition("BGDark Embrace", 2, _EFFECTS,
                      upgrade=UPGRADED, power=True)
