from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PROTECT


def test_upgraded_protect_plays_source_verified_effects():
    upgraded = PROTECT.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (30, 4, 1)
