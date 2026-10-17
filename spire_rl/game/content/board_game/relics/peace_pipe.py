"""Peace Pipe; source: relics/BGPeacePipe.java."""

from ....definitions import (Effect, EffectType, RelicDefinition, Target,
                             Trigger, TriggeredEffect)


RELIC = RelicDefinition("BGPeace Pipe", (
    TriggeredEffect(Trigger.CAMPFIRE_REST, 1.0, (
        Effect(EffectType.OFFER_MASTER_DECK_CARD_REMOVAL, 1, Target.SELF),
    )),
), usable_as_payment=True, price=8)
