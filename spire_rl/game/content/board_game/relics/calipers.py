"""Calipers; source: relics/BGCalipers.java.

The active source applies one stack of the base game's Blur power. It keeps
leftover Block through the next turn start, after enemy damage is resolved.
"""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition(
    "BGCalipers", (),
    active_effects=(Effect(EffectType.GAIN_BLOCK_RETENTION, 1, Target.SELF),),
    active_uses_per_combat=1,
    usable_as_payment=True,
    price=6,
)
