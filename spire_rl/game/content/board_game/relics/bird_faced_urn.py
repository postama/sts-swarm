"""Bird Faced Urn; source: relics/BGBirdFacedUrn.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition("BGBird Faced Urn", (
    TriggeredEffect(Trigger.POWER_CARD_PLAYED, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),
    )),
), usable_as_payment=True, price=9)
