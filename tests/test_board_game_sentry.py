import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ENEMIES, SENTRY_VARIANTS
from spire_rl.game.content.board_game.enemies.sentry import make_sentry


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


def test_sentry_rejects_unregistered_pattern():
    with pytest.raises(ValueError, match="Sentry pattern"):
        make_sentry("DD")
