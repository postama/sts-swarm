"""Fairy Potion; source: potions/BGFairyPotion.java."""

from ....definitions import (Effect, EffectType, PotionDefinition, Target,
                             Trigger, TriggeredEffect)


POTION = PotionDefinition("BGFairyPotion", (), (
    TriggeredEffect(Trigger.PLAYER_FATAL_HP_LOSS, 1.0, (
        Effect(EffectType.HEAL, 2, Target.SELF),
    )),
))
