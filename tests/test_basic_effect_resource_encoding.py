"""Plain damage and Block share typed resources across content kinds."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           RelicDefinition, Resource, Target, Trigger,
                           TriggeredEffect)
from spire_rl.game.definitions import EnemyMove


BLOCK = Effect(EffectType.GAIN_BLOCK, 3, Target.SELF)
DAMAGE = Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY)


def test_plain_block_resource_and_magnitude_match_card_and_relic():
    card = CardDefinition("block card", 1, (BLOCK,))
    relic = RelicDefinition("block relic", (
        TriggeredEffect(Trigger.COMBAT_START, 1.0, (BLOCK,)),
    ))
    for entity in (card, relic):
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.resource == Resource.PLAYER_BLOCK
                   and token.amount == math.log1p(3)
                   for token in mechanic_tokens(entity))


def test_plain_damage_targets_enemy_hp_and_keeps_normal_damage_kind():
    card = CardDefinition("damage card", 1, (DAMAGE,))
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.ENEMY_HP
               and token.damage_kind == DAMAGE.damage_kind
               and token.amount == math.log1p(4)
               for token in mechanic_tokens(card))


def test_chosen_enemy_damage_targets_enemy_hp():
    chosen = Effect(EffectType.DEAL_DAMAGE, 2, Target.CHOSEN_ENEMY)
    card = CardDefinition("chosen-damage", 1, (chosen,))
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.CHOSEN_ENEMY
               and token.resource == Resource.ENEMY_HP
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(card))


def test_area_player_damage_targets_player_hp():
    area = Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_PLAYERS)
    enemy = EnemyDefinition("area-enemy", 8, 0, moves=(EnemyMove(
        "splash", (1, 2, 3, 4, 5, 6), (area,)),))
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(enemy))


def test_recurring_and_immediate_draw_share_draw_pile_resource():
    card = CardDefinition("draw-and-repeat", 1, (
        Effect(EffectType.DRAW_CARDS, 1, Target.SELF),
        Effect(EffectType.GAIN_DRAW_PER_TURN, 1, Target.SELF),
    ))
    tokens = mechanic_tokens(card)
    for effect_type in (EffectType.DRAW_CARDS, EffectType.GAIN_DRAW_PER_TURN):
        assert any(token.effect_type == effect_type
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.amount == math.log1p(1)
                   for token in tokens)
