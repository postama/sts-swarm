"""Watcher Miracle holder; source: relics/BGMiracles.java."""

from ....definitions import BoardGameClass, Effect, EffectType, RelicDefinition, Resource, Target, Trigger, TriggeredEffect


RELIC = RelicDefinition(
    "BoardGame:BGMiracles",
    (TriggeredEffect(Trigger.COMBAT_START, 1.0,
                     (Effect(EffectType.GAIN_MIRACLES, 1, Target.SELF),),
                     requires_character=BoardGameClass.WATCHER),),
    stored_resource=Resource.MIRACLES,
    resource_capacity=5,
    resource_action_effects=(Effect(EffectType.GAIN_ENERGY, 1, Target.SELF),),
    usable_as_payment=False,
)
