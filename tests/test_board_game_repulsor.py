import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import ENEMIES, REPULSOR_VARIANTS
from spire_rl.game.content.board_game.enemies.repulsor import make_repulsor


def test_repulsor_patterns_map_die_halves_to_attacks():
    first, second = REPULSOR_VARIANTS
    assert ENEMIES[first.key] is first
    assert ENEMIES[second.key] is second
    assert [move.key for move in first.moves] == ["attack_3", "daze_attack"]
    assert [move.key for move in second.moves] == ["daze_attack", "attack_3"]
    assert [move.rolls for move in first.moves] == [(1, 2, 3), (4, 5, 6)]
    with pytest.raises(ValueError):
        make_repulsor("DD")


def test_repulsor_daze_attack_deals_one_and_adds_two_dazed():
    enemy = REPULSOR_VARIANTS[0]
    state = new_game(deck=("BGStrike_R",), cards=CARDS, enemy=enemy)
    state.enemy_move_index = 1
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    zones = result.hand + result.draw_pile + result.discard_pile
    assert zones.count("BGDazed") == 2


def test_repulsor_places_dazed_on_draw_top_before_next_hand():
    state = new_game(deck=("BGStrike_R",), cards=CARDS,
                     enemy=REPULSOR_VARIANTS[0], hand_size=1)
    state.hand = []
    state.draw_pile = ["BGStrike_R"]
    state.enemy_move_index = 1
    result = step(state, EndTurn())
    assert result.hand == ["BGDazed"]
    assert result.draw_pile[-1] == "BGDazed"
    assert result.player_hp == state.player_hp - 1


def test_repulsor_attack_three_respects_block_and_is_encoded():
    enemy = REPULSOR_VARIANTS[1]
    state = new_game(deck=("BGStrike_R",), cards=CARDS, enemy=enemy)
    state.enemy_move_index = 1
    state.block = 2
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    tokens = mechanic_tokens(enemy)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and token.amount > 0
               for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.target == Target.PLAYER
               and token.resource == Resource.DRAW_PILE_CARDS
               for token in tokens)
