import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import BOOK_OF_STABBING_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.book_of_stabbing import make_book_of_stabbing
from spire_rl.game.content.board_game.powers import PAINFUL_STABS


@pytest.mark.parametrize("ascension,hp,attacks", (
    (0, 30, (2, 4, 6, 6)),
    (1, 35, (3, 4, 5, 8)),
    (12, 36, (4, 4, 6, 8)),
))
def test_book_alternates_stabs_and_grows_stronger(ascension, hp, attacks):
    state = new_game(deck=(), cards=CARDS, enemy=make_book_of_stabbing(ascension))
    assert (state.enemy_hp, state.enemy_attack, state.enemy_power_stacks) == (
        hp, attacks[0], {PAINFUL_STABS.key: 1})
    expected_hp = 30
    for turn, damage in enumerate(attacks, 1):
        expected_hp -= damage
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_strength,
                state.enemy_power_stacks) == (
            expected_hp, turn, {PAINFUL_STABS.key: 1})


def test_book_double_stab_dazes_only_on_second_unblocked_hit():
    state = new_game(deck=(), cards=CARDS, enemy=make_book_of_stabbing())
    after = step(state, EndTurn())
    assert (after.player_hp, after.hand.count("BGDazed")) == (28, 1)

    blocked = new_game(deck=(), cards=CARDS, enemy=make_book_of_stabbing())
    blocked.block = 1
    after_blocked = step(blocked, EndTurn())
    assert (after_blocked.player_hp, after_blocked.hand.count("BGDazed")) == (29, 1)

    fully_blocked = new_game(deck=(), cards=CARDS, enemy=make_book_of_stabbing())
    fully_blocked.block = 2
    after_full_block = step(fully_blocked, EndTurn())
    assert (after_full_block.player_hp, after_full_block.hand.count("BGDazed")) == (30, 0)


@pytest.mark.parametrize("block,expected_hp,expected_dazed", (
    (2, 29, 1), (3, 30, 0),
))
def test_book_big_stab_painful_stabs_requires_hp_damage(
        block, expected_hp, expected_dazed):
    state = new_game(deck=(), cards=CARDS, enemy=make_book_of_stabbing(1))
    state.block = block
    after = step(state, EndTurn())
    assert (after.player_hp, after.hand.count("BGDazed")) == (
        expected_hp, expected_dazed)
    assert after.enemy_power_stacks[PAINFUL_STABS.key] == 1


def test_book_variants_are_registered_and_encode_power_toggle():
    assert {enemy.key for enemy in BOOK_OF_STABBING_VARIANTS} == {
        "BGBookOfStabbing", "BGBookOfStabbing_a1", "BGBookOfStabbing_a12"}
    for enemy in BOOK_OF_STABBING_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert any(token.effect_type == EffectType.REMOVE_POWER and
                   token.target == Target.ENEMY for token in tokens)
        double_stab = next(move for move in enemy.scripted_moves
                           if move.key == "double_stab")
        big_stab = next(move for move in enemy.scripted_moves
                        if move.key == "big_stab")
        assert [effect.target for effect in double_stab.effects
                if effect.type == EffectType.DEAL_DAMAGE] == [
                    Target.ALL_PLAYERS, Target.ALL_PLAYERS]
        assert big_stab.effects[0].target == Target.PLAYER
        assert sum(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_PLAYERS
                   for token in tokens) == 2


def test_book_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_book_of_stabbing(21)
