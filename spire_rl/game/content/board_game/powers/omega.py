"""Omega's end-turn damage; source: powers/BGOmegaPower.java.

The printed power chooses one row; pinned Java damages all enemies.
"""

from ....definitions import (DamageKind, Effect, EffectType, PowerDefinition,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGOmegaPower", (), (
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.CHOSEN_ENEMY_ROW,
               damage_kind=DamageKind.THORNS),
    ), scale_with_power_stacks=True),
))
