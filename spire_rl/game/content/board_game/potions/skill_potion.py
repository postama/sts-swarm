"""Skill Potion; source: potions/BGSkillPotion.java."""

from ....definitions import Effect, EffectType, PotionDefinition, Target
from ..powers.burst import POWER as BURST


POTION = PotionDefinition("BGSkillPotion", (
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=BURST),
))
