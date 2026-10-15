"""Pinned source: powers/BGCorpseExplosionPower.java."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PowerDefinition, Resource, Target, Trigger)
from spire_rl.game.content.board_game.powers import CORPSE_EXPLOSION, POWERS
from spire_rl.game.definitions import DamageKind


def test_corpse_explosion_power_encodes_death_damage_and_row():
    assert isinstance(CORPSE_EXPLOSION, PowerDefinition)
    assert POWERS[CORPSE_EXPLOSION.key] is CORPSE_EXPLOSION
    triggered = CORPSE_EXPLOSION.triggered_effects[0]
    assert triggered.trigger == Trigger.ENEMY_DEFEATED
    assert triggered.scale_with_power_stacks
    assert triggered.requires_other_living_enemy
    effect = triggered.effects[0]
    assert (effect.type, effect.target, effect.amount, effect.damage_kind) == (
        EffectType.DEAL_DAMAGE, Target.ENEMY_ROW, 1, DamageKind.THORNS)
    tokens = mechanic_tokens(CORPSE_EXPLOSION)
    assert any(token.kind == 162 and token.resource == Resource.LIVING_ENEMIES
               for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY_ROW
               and token.amount == math.log1p(1) for token in tokens)
