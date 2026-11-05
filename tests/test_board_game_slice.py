from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SLICE


@pytest.mark.parametrize("key,base", (("BGSlice", 1), ("BGSlice+", 2)))
@pytest.mark.parametrize("shivs", (0, 1))
def test_slice_adds_damage_for_held_shiv_before_attack_modifiers(key, base, shivs):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    state.shivs = shivs
    state.player_strength = 1
    state.enemy_vulnerable = 1
    state.enemy_block = 1
    result = step(state, PlayCard(0))
    expected_damage = 2 * (base + shivs + 1) - 1
    assert (result.enemy_hp, result.shivs, result.energy) == (
        30 - expected_damage, shivs, state.energy)
    assert (result.enemy_vulnerable, result.attacks_played_this_turn) == (0, 1)


def test_slice_registered_and_encodes_shiv_damage_bonus():
    assert CARDS[SLICE.key] is SLICE
    assert CARDS[SLICE.upgrade.key] is SLICE.upgrade
    for card in (SLICE, SLICE.upgrade):
        tokens = [token for token in mechanic_tokens(card) if token.effect_type]
        assert tokens[0].effect_type == EffectType.DEAL_DAMAGE
        assert tokens[0].resource == Resource.SHIVS
        assert tokens[0].bonus_if_shivs > 0


def test_slice_three_shivs_grant_only_one_bonus_on_chosen_enemy():
    for card, base in ((SLICE, 1), (SLICE.upgrade, 2)):
        state = new_game(deck=(), cards=CARDS, enemies=(
            EnemyDefinition("first", 10, 0), EnemyDefinition("second", 10, 0)))
        state.hand = [card.key]
        state.shivs = 3
        state.enemy_members[1].block = 1
        after = step(state, PlayCard(0, enemy_index=1))
        assert [enemy.hp for enemy in after.enemy_members] == [
            10, 10 - base]
        assert after.shivs == 3

        token = next(token for token in mechanic_tokens(card)
                     if token.effect_type == EffectType.DEAL_DAMAGE)
        assert token.target == Target.ENEMY
        assert token.resource == Resource.SHIVS
        assert token.amount == log1p(base)
        assert token.bonus_if_shivs == log1p(1)
