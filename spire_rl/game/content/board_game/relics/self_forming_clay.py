"""Self-Forming Clay; source: relics/BGSelfFormingClay.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target


RELIC = RelicDefinition("BGSelf Forming Clay", (), active_effects=(
    Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),
), active_uses_per_combat=1, active_requires_player_hp_loss=True, usable_as_payment=True, price=8)
