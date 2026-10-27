import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ENEMIES, SENTRY_VARIANTS
from spire_rl.game.content.board_game.enemies.sentry import make_sentry
from spire_rl.game.engine import _set_enemy_move_for_roll


@pytest.mark.parametrize("pattern,hp,first_attack,second_attack", (
    ("3D", 8, 3, 0), ("D3", 7, 0, 3), ("2D", 7, 2, 0),
))
def test_sentry_base_patterns_follow_die_halves(pattern, hp, first_attack, second_attack):
    enemy = make_sentry(pattern)
    assert (enemy.hp, [move.rolls for move in enemy.moves]) == (
        hp, [(1, 2, 3), (4, 5, 6)])
    for move_index, damage in ((0, first_attack), (1, second_attack)):
        state = new_game(deck=(), cards=CARDS, enemy=enemy)
        state.enemy_move_index = move_index
        state = step(state, EndTurn())
        assert (state.player_hp, state.hand.count("BGDazed")) == (
            30 - damage, 0 if damage else 1)


@pytest.mark.parametrize("pattern,expected", (
    ("3D", ((27, 0), (30, 1))),
    ("D3", ((30, 1), (27, 0))),
    ("2D", ((28, 0), (30, 1))),
))
def test_sentry_each_die_half_selects_source_move(pattern, expected):
    enemy = make_sentry(pattern)
    for index, outcome in enumerate(expected):
        for roll in (index * 3 + 1, index * 3 + 2, index * 3 + 3):
            state = new_game(deck=(), cards=CARDS, enemy=enemy)
            _set_enemy_move_for_roll(state, roll)
            result = step(state, EndTurn())
            assert (result.player_hp, result.hand.count("BGDazed")) == outcome


def test_sentry_beam_uses_block_before_player_hp():
    state = new_game(deck=(), cards=CARDS, enemy=make_sentry("3D"))
    _set_enemy_move_for_roll(state, 1)
    state.block = 2
    result = step(state, EndTurn())
    assert (result.player_hp, result.block) == (29, 0)


@pytest.mark.parametrize("ascension,hp", ((1, 8), (12, 9)))
def test_ascended_two_d_sentry_alternates_beam_and_double_daze(ascension, hp):
    state = new_game(deck=(), cards=CARDS, enemy=make_sentry("2D", ascension))
    assert (state.enemy_hp, state.enemy_attack) == (hp, 0)
    expected = ((30, 2, 1), (28, 0, 0), (28, 2, 2), (26, 0, 0))
    for player_hp, next_attack, dazed_in_hand in expected:
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_attack,
                state.hand.count("BGDazed")) == (
            player_hp, next_attack, dazed_in_hand)


def test_sentry_variants_are_registered_and_encode_die_or_scripted_moves():
    assert {enemy.key for enemy in SENTRY_VARIANTS} == {
        "BGSentry_3D", "BGSentry_D3", "BGSentry_2D",
        "BGSentry_2D_a1", "BGSentry_2D_a12"}
    for enemy in SENTRY_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
                   and token.target in (Target.PLAYER, Target.ALL_PLAYERS)
                   for token in tokens)
        assert any(token.kind == (34 if enemy.scripted_moves else 14)
                   for token in tokens)


def test_ascension_twelve_sentry_opening_dazed_is_area_but_later_two_are_not():
    enemy = make_sentry("2D", 12)
    opening, _, double_daze = enemy.scripted_moves
    assert (opening.effects[0].amount, opening.effects[0].target) == (
        1, Target.ALL_PLAYERS)
    assert (double_daze.effects[0].amount, double_daze.effects[0].target) == (
        2, Target.PLAYER)
    state = new_game(deck=(), cards=CARDS, enemy=enemy)
    after = step(state, EndTurn())
    assert after.hand.count("BGDazed") == 1
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS
               for token in mechanic_tokens(enemy))


def test_sentry_model_inputs_link_damage_and_dazed_to_distinct_resources():
    tokens = mechanic_tokens(make_sentry("2D", 12))
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(2) for token in tokens)


def test_sentry_rejects_unregistered_pattern():
    with pytest.raises(ValueError, match="Sentry pattern"):
        make_sentry("DD")
