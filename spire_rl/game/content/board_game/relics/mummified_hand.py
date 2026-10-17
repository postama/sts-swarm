"""Mummified Hand; source: relics/BGMummifiedHand.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGMummified Hand", (), active_effects=(
    Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),
), active_uses_per_combat=1, active_requires_power_played_this_turn=True, usable_as_payment=True, price=10)
