"""Rushdown; source: powers/BGRushdownPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Stance,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGRushdownPower", (), (
    TriggeredEffect(Trigger.STANCE_CHANGED, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), scale_with_power_stacks=True, requires_stance=Stance.WRATH,
        max_triggers_per_turn=1),
))
