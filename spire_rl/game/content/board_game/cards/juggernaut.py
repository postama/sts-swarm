"""Juggernaut and upgrade; source: cards/BGRed/BGJuggernaut.java."""

from ....definitions import CardDefinition, Effect, EffectType, Target
from ..powers.juggernaut import POWER as JUGGERNAUT


def _effects(stacks: int) -> tuple[Effect, ...]:
    return (Effect(EffectType.APPLY_POWER, stacks, Target.SELF,
                   power=JUGGERNAUT),)


UPGRADED = CardDefinition("BGJuggernaut+", 2, _effects(2), power=True)
CARD = CardDefinition("BGJuggernaut", 2, _effects(1),
                      power=True, upgrade=UPGRADED)
