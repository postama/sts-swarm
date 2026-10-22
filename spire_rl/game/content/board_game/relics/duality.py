"""Duality; source: relics/BGDuality.java."""

from ....definitions import (DamageKind, Effect, EffectType, RelicDefinition,
                             Target, Trigger, TriggeredEffect)
from ..cards.duality_2_block import CARD as BLOCK_OPTION
from ..cards.duality_2_damage import CARD as DAMAGE_OPTION


_BLOCK = BLOCK_OPTION.effects[0]
_DAMAGE = DAMAGE_OPTION.effects[0]

RELIC = RelicDefinition("BGDuality", (
    TriggeredEffect(Trigger.DIE_LOCK, 1.0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF,
               min_enemy_roll=2, max_enemy_roll=2),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY,
               min_enemy_roll=4, max_enemy_roll=4,
               damage_kind=DamageKind.THORNS),
    )),
), die_ability_options=((_BLOCK,), (_DAMAGE,)),
    die_two_ability_effects=(_BLOCK,), die_two_compatible=True, usable_as_payment=True, price=8)
