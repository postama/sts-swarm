"""Dark Embrace exhaust draw; source: powers/BGDarkEmbracePower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Target, Trigger, TriggeredEffect


POWER = PowerDefinition("BGDark Embrace", (), (
    TriggeredEffect(Trigger.CARD_EXHAUST, 1.0, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
    ), scale_with_power_stacks=True, requires_living_enemy=True),
))
