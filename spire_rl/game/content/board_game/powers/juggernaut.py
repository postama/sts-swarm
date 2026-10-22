"""Juggernaut; source: powers/BGJuggernautPower.java."""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGJuggernaut", (), triggered_effects=(
    TriggeredEffect(Trigger.PLAYER_BLOCK_GAINED, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True, requires_living_enemy=True,
       max_player_block_exclusive=20),
))
