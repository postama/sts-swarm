"""Body Slam and upgrade; source: cards/BGRed/BGBodySlam.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target

_EFFECTS = (Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),)

UPGRADED = CardDefinition("BGBody Slam+", 0, _EFFECTS)
CARD = CardDefinition("BGBody Slam", 1, _EFFECTS, upgrade=UPGRADED)
