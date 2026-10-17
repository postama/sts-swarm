"""Golden Idol; source: relics/BGGoldenIdol.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGGolden Idol", (
    TriggeredEffect(Trigger.VICTORY, 1.0, (
        Effect(EffectType.GAIN_GOLD, 1, Target.SELF),
    )),
), usable_as_payment=True, price=4)
