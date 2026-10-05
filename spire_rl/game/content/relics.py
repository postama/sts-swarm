"""Relic data for the first combat scenario."""

from ..definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect


LUCKY_SHIELD = RelicDefinition(
    "lucky_shield",
    (TriggeredEffect(Trigger.TURN_START, 1 / 6, (Effect(EffectType.GAIN_BLOCK, 3, Target.SELF),)),),
)

RELICS: dict[str, RelicDefinition] = {LUCKY_SHIELD.key: LUCKY_SHIELD}
