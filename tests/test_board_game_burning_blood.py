from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import BURNING_BLOOD


def test_burning_blood_heals_one_on_victory():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(BURNING_BLOOD,), enemy_hp=1,
                     player_hp=3, player_max_hp=5, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", 4)
