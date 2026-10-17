"""Runic Pyramid; source: relics/BGRunicPyramid.java.

The board-game relic is a once-per-combat activation that Retains any number
of cards for one turn.
"""

from ....definitions import Effect, EffectType, RelicDefinition, Target
from ..powers.one_turn_retain_cards import POWER as ONE_TURN_RETAIN


RELIC = RelicDefinition("BGRunic Pyramid", (), active_effects=(
    Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=ONE_TURN_RETAIN),
), active_uses_per_combat=1, usable_as_payment=True, price=6)
