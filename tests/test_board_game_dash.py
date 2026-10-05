from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DASH


def test_dash_deals_two_damage_then_grants_two_block():
    state = new_game(deck=(DASH.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (28, 2, 1)
