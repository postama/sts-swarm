from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SHIV_SURROGATE


def test_upgraded_shiv_surrogate_plays_source_verified_effects():
    upgraded = SHIV_SURROGATE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (28, 0, 3)
    assert result.exhaust_pile == [upgraded.key]
