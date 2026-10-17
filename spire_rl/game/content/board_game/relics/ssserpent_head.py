"""Ssserpent Head; source: relics/BGSsserpentHead.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGSsserpentHead", (
    TriggeredEffect(Trigger.EVENT_ROOM_ENTERED, 1.0, (
        Effect(EffectType.GAIN_GOLD, 2, Target.SELF),
    ), requires_non_ending_region=True),
), usable_as_payment=True, price=6)
