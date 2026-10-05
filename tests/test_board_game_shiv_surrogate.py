from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SHIV_SURROGATE


def test_shiv_surrogate_deals_one_damage_and_exhausts():
    state = new_game(deck=(SHIV_SURROGATE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)
    assert result.exhaust_pile == [SHIV_SURROGATE.key]
