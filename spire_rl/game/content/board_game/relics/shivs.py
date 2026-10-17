"""Shiv token holder; source: relics/BGShivs.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Resource, Target


RELIC = RelicDefinition(
    "BoardGame:BGShivs", (), stored_resource=Resource.SHIVS,
    resource_capacity=5,
    resource_action_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
    usable_as_payment=False,
)
