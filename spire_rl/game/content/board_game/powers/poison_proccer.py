"""Player-side Poison proccer; source: powers/BGPoisonProccerPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Target,
                             Trigger, TriggeredEffect)


POWER = PowerDefinition("BGPoisonProccerPower", (), (
    TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0, (
        Effect(EffectType.PROC_POISON, 0, Target.ALL_ENEMIES),
    )),
), max_stacks=1)
