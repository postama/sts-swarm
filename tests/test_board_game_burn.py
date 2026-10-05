from spire_rl.game import EndTurn, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import BURN, CARDS


def test_burn_is_unplayable_and_deals_one_turn_end_damage():
    state = new_game(deck=(BURN.key,), cards=CARDS, enemy_attack=0, hand_size=1)
    assert legal_actions(state) == (EndTurn(),)
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert result.hand == [BURN.key]
