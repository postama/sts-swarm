"""Combust; source: powers/BGCombustPower.java.

The source's HP-loss action is commented out. The printed activation chooses
one row, unlike pinned Java's all-enemies action. An unused activation fires
when the turn ends.
"""

from ....definitions import DamageKind, Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition(
    "BGCombust", (),
    active_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
                           damage_kind=DamageKind.THORNS),),
    active_uses_per_turn=1,
    auto_activate_at_end_turn=True,
    active_scales_with_stacks=True,
)
