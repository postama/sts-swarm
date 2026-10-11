import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


def test_resource_hits_resolve_separately_against_block_and_strength():
    card = CardDefinition("resource_hits_test", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
               repeat_resource=Resource.MIRACLES),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = 3
    state.player_strength = 1
    state.enemy_block = 4
    played = step(state, PlayCard(0))
    assert (played.enemy_block, played.enemy_hp, played.miracles) == (0, 15, 3)


def test_resource_hits_encode_hit_count_relation():
    card = CardDefinition("resource_hit_encoding_test", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
               repeat_resource=Resource.MIRACLES),
    ))
    assert any(token.kind == 86 and token.resource == Resource.MIRACLES
               and token.effect_type == EffectType.DEAL_DAMAGE
               and token.amount == pytest.approx(math.log1p(1))
               for token in mechanic_tokens(card))


def test_resource_hits_count_remaining_miracles_after_card_cost():
    card = CardDefinition("resource_hits_cost_test", 1, (
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
               repeat_resource=Resource.MIRACLES),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.energy = 0
    state.miracles = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.miracles) == (18, 1)


def test_zero_resource_hits_deal_no_damage_but_spend_attack_debuffs():
    card = CardDefinition("resource_hits_zero_test", 0, (
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 2, Target.ENEMY,
               repeat_resource=Resource.MIRACLES),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.player_weak = 1
    state.enemy_vulnerable = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_weak, played.enemy_vulnerable) == (20, 0, 0)


def test_resource_hits_require_enemy_damage():
    with pytest.raises(ValueError):
        Effect(EffectType.DEAL_DAMAGE_PER_RESOURCE, 1, Target.SELF,
               repeat_resource=Resource.MIRACLES)


def test_resource_repeated_block_grants_block_per_miracle():
    card = CardDefinition("resource_block_test", 0, (
        Effect(EffectType.GAIN_BLOCK_PER_RESOURCE, 1, Target.SELF,
               repeat_resource=Resource.MIRACLES),
    ))
    state = new_game(deck=(), cards={card.key: card}, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = 3
    state.player_dexterity = 1
    played = step(state, PlayCard(0))
    assert played.block == 6
    assert any(token.kind == 86 and token.resource == Resource.MIRACLES
               and token.effect_type == EffectType.GAIN_BLOCK
               for token in mechanic_tokens(card))
