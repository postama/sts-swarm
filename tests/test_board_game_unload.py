import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, UNLOAD


@pytest.mark.parametrize("key,shiv_bonus,remaining_hp", (
    ("BGUnload", 1, 19), ("BGUnload+", 2, 17),
))
def test_unload_hits_then_spends_shivs_with_bonus_damage(key, shiv_bonus, remaining_hp):
    assert CARDS[key].effects[1].amount == shiv_bonus
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    state.shivs = 2
    state.player_strength = 1
    state.shiv_damage_bonus = 1
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.shivs) == (27, 2)
    result = step(step(pending, ChooseEnemyTarget(0)), ChooseEnemyTarget(0))
    assert (result.enemy_hp, result.shivs, result.energy) == (
        remaining_hp, 0, state.energy - 1)
    assert (result.attacks_played_this_turn, result.cards_played_this_turn) == (3, 1)


def test_unload_without_shivs_only_deals_base_attack():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = ["BGUnload"]
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.shivs) == (28, 0)


def test_unload_registered_and_encodes_spent_shivs():
    assert CARDS[UNLOAD.key] is UNLOAD
    assert CARDS[UNLOAD.upgrade.key] is UNLOAD.upgrade
    for card in (UNLOAD, UNLOAD.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.THROW_ALL_SHIVS and
                   token.target == Target.CHOSEN_ENEMY and
                   token.resource == Resource.SHIVS for token in tokens)
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens) == 2


def test_unload_shivs_can_change_target_after_first_enemy_dies():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 4, 0), EnemyDefinition("second", 10, 0)))
    state.hand = [UNLOAD.key]
    state.shivs = 2
    pending = step(state, PlayCard(0, enemy_index=0))
    assert [enemy.hp for enemy in pending.enemy_members] == [2, 10]
    assert legal_actions(pending) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))

    first = step(pending, ChooseEnemyTarget(0))
    assert [enemy.hp for enemy in first.enemy_members] == [0, 10]
    assert legal_actions(first) == (ChooseEnemyTarget(1),)
    second = step(first, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in second.enemy_members] == [0, 8]
    assert (second.shivs, second.attacks_played_this_turn) == (0, 3)


def test_unload_shivs_consume_target_block_and_vulnerable_per_hit():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 20, 0), EnemyDefinition("second", 20, 0)))
    state.hand = [UNLOAD.key]
    state.shivs = 2
    state.enemy_members[1].block = 1
    state.enemy_members[1].vulnerable = 1
    pending = step(state, PlayCard(0, enemy_index=0))
    first = step(pending, ChooseEnemyTarget(1))
    assert (first.enemy_members[1].hp, first.enemy_members[1].vulnerable) == (17, 0)
    second = step(first, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in second.enemy_members] == [18, 15]
