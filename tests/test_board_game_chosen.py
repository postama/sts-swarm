import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.enemies import CHOSEN, CHOSEN_VARIANTS, ENEMIES


def test_chosen_opens_with_dazed_then_alternates_debuff_and_strength():
    state = new_game(deck=(), cards=CARDS, enemy=CHOSEN)
    assert (state.enemy_hp, state.enemy_attack) == (14, 1)
    expected = (
        (29, 3, 0, 1),
        (26, 5, 0, 2),
        (21, 4, 1, 0),
        (17, 6, 1, 2),
        (11, 5, 2, 0),
    )
    for hp, next_attack, strength, dazed_in_hand in expected:
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_attack, state.enemy_strength,
                state.hand.count("BGDazed")) == (
            hp, next_attack, strength, dazed_in_hand)


def test_chosen_encoder_preserves_damage_dazed_strength_and_loop():
    assert ENEMIES[CHOSEN.key] is CHOSEN
    tokens = mechanic_tokens(CHOSEN)
    assert any(t.kind == 34 for t in tokens)
    assert sum(t.effect_type == EffectType.DEAL_DAMAGE
               and t.target == Target.PLAYER for t in tokens) == 2
    assert sum(t.effect_type == EffectType.DEAL_DAMAGE
               and t.target == Target.ALL_PLAYERS for t in tokens) == 1
    assert sum(t.effect_type == EffectType.ADD_TO_DRAW_TOP for t in tokens) == 2
    assert CHOSEN.scripted_moves[0].effects[0].target == Target.ALL_PLAYERS
    assert CHOSEN.scripted_moves[0].effects[1].target == Target.ALL_PLAYERS
    assert CHOSEN.scripted_moves[1].effects[1].target == Target.PLAYER
    assert any(t.effect_type == EffectType.GAIN_STRENGTH
               and t.target == Target.ENEMY for t in tokens)


@pytest.mark.parametrize("chosen,hp", tuple(zip(CHOSEN_VARIANTS, (14, 16))))
def test_chosen_opening_dazed_is_added_even_when_damage_is_blocked(chosen, hp):
    state = new_game(deck=(), cards=CARDS, enemy=chosen)
    assert state.enemy_hp == hp
    state.block = 1
    after_opening = step(state, EndTurn())
    assert after_opening.player_hp == 30
    assert after_opening.block == 0
    assert after_opening.hand.count("BGDazed") == 1
    assert after_opening.enemy_attack == 3
