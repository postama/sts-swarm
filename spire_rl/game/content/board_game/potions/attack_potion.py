"""Attack Potion; source: potions/BGAttackPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..powers.double_attack import POWER as DOUBLE_ATTACK


POTION = PotionDefinition("BGAttackPotion", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK),
))
