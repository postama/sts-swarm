"""Du-Vu Doll; source: relics/BGDuVuDoll.java."""

from ....definitions import (CardKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGDu-Vu Doll", (
    TriggeredEffect(Trigger.CARD_DRAW, 1.0, (
        Effect(EffectType.GAIN_TEMP_STRENGTH, 1, Target.SELF),
    ), drawn_card_kinds=(CardKind.CURSE,)),
), usable_as_payment=True, price=7)
