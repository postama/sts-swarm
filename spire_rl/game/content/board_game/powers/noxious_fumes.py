"""Single-target Noxious Fumes; source: powers/BGNoxiousFumesPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGNoxiousFumes", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.APPLY_POISON, 1, Target.CHOSEN_ENEMY),
    ), scale_with_power_stacks=True),
))
