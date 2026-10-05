from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, FOREIGN_INFLUENCE


def test_foreign_influence_deals_three_damage_for_two_energy():
    state = new_game(deck=(FOREIGN_INFLUENCE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (27, 1)
