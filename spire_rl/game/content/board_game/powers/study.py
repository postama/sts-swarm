"""Study's Calm draw; source: powers/BGStudyPower.java."""

from ....definitions import (Effect, EffectType, PowerDefinition, Stance,
                             Target, Trigger, TriggeredEffect)


POWER = PowerDefinition("BGStudyPower", (), (
    TriggeredEffect(Trigger.TURN_START_AFTER_DRAW, 1.0, (
        Effect(EffectType.DRAW_CARDS, 2, Target.SELF),
    ), requires_stance=Stance.CALM),
))
