import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Resource, Trigger, new_game
from spire_rl.game.content.board_game.cards import STRIKE_RED
from spire_rl.game.content.board_game.relics import BAG_OF_PREPARATION, RELICS


def test_common_relic_is_eligible_as_event_payment():
    assert BAG_OF_PREPARATION.usable_as_payment is True


def test_bag_of_preparation_source_trade_price_is_seven_gold():
    assert BAG_OF_PREPARATION.price == 7


def test_bag_of_preparation_draws_two_extra_at_combat_start():
    state = new_game(deck=(STRIKE_RED.key,) * 5, cards={STRIKE_RED.key: STRIKE_RED},
                     hand_size=2, relics=(BAG_OF_PREPARATION,))
    assert (len(state.hand), len(state.draw_pile)) == (4, 1)


def test_bag_of_preparation_draws_only_available_cards_and_encodes_two():
    assert RELICS[BAG_OF_PREPARATION.key] is BAG_OF_PREPARATION
    state = new_game(deck=(STRIKE_RED.key,) * 3,
                     cards={STRIKE_RED.key: STRIKE_RED},
                     hand_size=2, relics=(BAG_OF_PREPARATION,))
    assert (len(state.hand), len(state.draw_pile)) == (3, 0)
    tokens = mechanic_tokens(BAG_OF_PREPARATION)
    assert any(token.trigger == Trigger.COMBAT_START for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(2) for token in tokens)
