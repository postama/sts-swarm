"""Enemy Poison tokens; source: powers/BGPoisonPower.java."""

from ....definitions import Effect, EffectType, PowerDefinition, Resource, Target


POWER = PowerDefinition("BGPoison", (
    Effect(EffectType.APPLY_POISON, 1, Target.ENEMY),
), max_stacks=30, shared_pool_resource=Resource.TOTAL_ENEMY_POISON)
