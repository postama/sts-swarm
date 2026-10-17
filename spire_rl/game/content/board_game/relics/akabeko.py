"""Akabeko; source: relics/BGAkabeko.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target
from ..powers.akabeko import POWER as AKABEKO_POWER


RELIC = RelicDefinition(
    "BGAkabeko", (),
    active_effects=(Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=AKABEKO_POWER),),
    active_uses_per_combat=1,
    usable_as_payment=True,
    price=6,
)
