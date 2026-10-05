from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED


def test_ironclad_strike_base_card():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS, hand_size=1)
    next_state = step(state, PlayCard(0))
    assert (STRIKE_RED.cost, next_state.enemy_hp, next_state.energy) == (1, 29, 2)


def test_upgraded_ironclad_strike_deals_two_damage():
    upgraded = STRIKE_RED.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (28, 2)
