"""Terror and upgrade; source: cards/BGGreen/BGTerror.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

EFFECTS = (Effect(EffectType.APPLY_VULNERABLE, 1, Target.ENEMY),)
UPGRADED = CardDefinition("BGTerror+", 1, EFFECTS)
CARD = CardDefinition("BGTerror", 1, EFFECTS, exhaust=True, upgrade=UPGRADED)
