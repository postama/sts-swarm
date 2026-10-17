"""Cracked Core; source: relics/BGCrackedCore.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..orbs import LIGHTNING

RELIC = RelicDefinition(
    "BGCrackedCore",
    (TriggeredEffect(Trigger.PRE_BATTLE, 1.0,
                     (Effect(EffectType.CHANNEL_ORB, 1, Target.SELF, orb=LIGHTNING),)),),
    usable_as_payment=False,
)
