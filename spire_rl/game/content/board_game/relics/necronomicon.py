"""Necronomicon; source: relics/BGNecronomicon.java."""

from ....definitions import Effect, EffectType, RelicDefinition, Target, Trigger, TriggeredEffect
from ..powers.double_attack import POWER as DOUBLE_ATTACK


_REPLAY = Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK)

RELIC = RelicDefinition("BGNecronomicon", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF, power=DOUBLE_ATTACK,
               min_enemy_roll=1, max_enemy_roll=1),
    )),
), die_ability_effects=(_REPLAY,), usable_as_payment=True, price=9)
