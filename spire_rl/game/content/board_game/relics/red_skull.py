"""Red Skull; source: relics/BGRedSkull.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGRed Skull", (
    TriggeredEffect(Trigger.DRAW_PILE_SHUFFLED, 1.0, (
        Effect(EffectType.GAIN_STRENGTH, 1, Target.SELF),
    ), max_triggers_per_combat=1),
), usable_as_payment=True, price=8)
