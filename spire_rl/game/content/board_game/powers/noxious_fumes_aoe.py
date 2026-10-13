"""Area Noxious Fumes; source: powers/BGNoxiousFumesAOEPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGNoxiousFumesAOE", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.APPLY_POISON, 1, Target.ALL_ENEMIES),
    ), scale_with_power_stacks=True),
))
