from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SWIFT_STRIKE


def test_swift_strike_deals_one_damage_at_zero_cost():
    state = new_game(deck=(SWIFT_STRIKE.key,), cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (29, 3)
