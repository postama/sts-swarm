from spire_rl.game import new_game
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.relics import BAG_OF_PREPARATION


def test_common_relic_is_eligible_as_event_payment():
    assert BAG_OF_PREPARATION.usable_as_payment is True


def test_bag_of_preparation_source_trade_price_is_seven_gold():
    assert BAG_OF_PREPARATION.price == 7


def test_bag_of_preparation_draws_two_extra_at_combat_start():
    state = new_game(deck=(STRIKE_RED.key,) * 5, cards={STRIKE_RED.key: STRIKE_RED},
                     hand_size=2, relics=(BAG_OF_PREPARATION,))
    assert (len(state.hand), len(state.draw_pile)) == (4, 1)
