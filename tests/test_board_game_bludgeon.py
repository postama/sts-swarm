from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import BLUDGEON, CARDS


def test_bludgeon_spends_three_energy_and_deals_seven_damage():
    state = new_game(deck=(BLUDGEON.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (23, 0)
