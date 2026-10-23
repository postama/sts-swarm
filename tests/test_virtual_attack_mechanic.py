import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseEnemyTarget, Effect, EffectType,
                           EnemyDefinition, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD as SHIV
from spire_rl.game.engine import _resolve


def test_virtual_attacks_share_attack_damage_but_do_not_spend_shivs_or_accuracy():
    state = new_game(deck=(), enemy_hp=20, enemy_attack=0)
    state.shivs = 2
    state.shiv_damage_bonus = 2
    state.player_weak = 1
    state.enemy_vulnerable = 1
    effect = Effect(EffectType.PLAY_VIRTUAL_ATTACK, 3, Target.ENEMY, card=SHIV)
    _resolve(state, effect)
    assert (state.enemy_hp, state.shivs, state.shiv_damage_bonus) == (17, 2, 2)
    assert (state.player_weak, state.enemy_vulnerable) == (0, 0)
    assert (state.attacks_played_this_turn, state.cards_played_this_turn) == (3, 0)


def test_virtual_attack_requires_attack_card_and_encodes_its_damage():
    non_attack = CardDefinition("not_attack", 0, ())
    with pytest.raises(ValueError):
        Effect(EffectType.PLAY_VIRTUAL_ATTACK, 1, Target.ENEMY, card=non_attack)
    effect = Effect(EffectType.PLAY_VIRTUAL_ATTACK, 2, Target.ENEMY, card=SHIV)
    card = CardDefinition("virtual_attack_source", 0, (effect,))
    types = [token.effect_type for token in mechanic_tokens(card) if token.effect_type]
    assert EffectType.PLAY_VIRTUAL_ATTACK in types
    assert EffectType.DEAL_DAMAGE in types


def test_repeated_virtual_attacks_choose_living_targets_one_hit_at_a_time():
    state = new_game(deck=(), enemies=(EnemyDefinition("first", 10, 0),
                                       EnemyDefinition("second", 10, 0)))
    state.player_strength = 1
    state.player_weak = 1
    effect = Effect(EffectType.PLAY_VIRTUAL_ATTACK, 2,
                    Target.CHOSEN_ENEMY, card=SHIV)
    _resolve(state, effect)
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    first = step(state, ChooseEnemyTarget(1))
    assert (first.enemy_hp, first.enemy_members[1].hp, first.player_weak) == (10, 9, 0)
    assert set(legal_actions(first)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    second = step(first, ChooseEnemyTarget(0))
    assert (second.enemy_hp, second.enemy_members[1].hp) == (8, 9)
    assert (second.attacks_played_this_turn, second.cards_played_this_turn) == (2, 0)
    tokens = mechanic_tokens(CardDefinition("chosen_virtual", 0, (effect,)))
    assert any(token.effect_type == EffectType.PLAY_VIRTUAL_ATTACK
               and token.target == Target.CHOSEN_ENEMY
               and token.amount == math.log1p(2) for token in tokens)
