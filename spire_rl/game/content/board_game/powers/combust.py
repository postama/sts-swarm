"""Combust; source: powers/BGCombustPower.java.

The source's HP-loss action is commented out. Activation deals Thorns damage
to a row, and an unused activation fires when the turn ends.
"""

from ....definitions import DamageKind, Effect, EffectType, PowerDefinition, Target


POWER = PowerDefinition(
    "BGCombust", (),
    active_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.ALL_ENEMIES,
                           damage_kind=DamageKind.THORNS),),
    active_uses_per_turn=1,
    auto_activate_at_end_turn=True,
    active_scales_with_stacks=True,
)
