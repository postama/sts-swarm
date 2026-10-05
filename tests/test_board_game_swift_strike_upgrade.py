from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SWIFT_STRIKE


def test_upgraded_swift_strike_plays_source_verified_effects():
    upgraded = SWIFT_STRIKE.upgraded()
    state = new_game(deck=(upgraded.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.block, result.energy) == (28, 0, 3)
