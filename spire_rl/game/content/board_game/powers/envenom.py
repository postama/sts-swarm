"""Envenom; source: powers/BGEnvenomPower.java.

The source leaves Shiv/Cunning Potion activation as a TODO. Both are normal
attacks in this simulator, so they activate this trigger.
"""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BoardGame:BGEnvenomPower", (), (
    TriggeredEffect(Trigger.PLAYER_NORMAL_ATTACK, 1.0, (
        Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
    ), scale_with_power_stacks=True, requires_living_enemy=True,
        defer_to_action_end=True),
))
