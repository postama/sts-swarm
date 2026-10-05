from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, IMPERVIOUS


def test_upgraded_impervious_plays_source_verified_effects():
    upgraded = IMPERVIOUS.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (30, 8, 1)
    assert result.exhaust_pile == [upgraded.key]
