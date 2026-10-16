"""Discarded merchant marker is owned state, not a reward or payment relic."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import new_game
from spire_rl.game.content.board_game.relics import RELICS, DISCARDED_MERCHANT_EVENT
from spire_rl.game.relic_deck import BOARD_GAME_RELIC_DECK


def test_discarded_merchant_event_marker_cannot_spawn_or_pay():
    relic = DISCARDED_MERCHANT_EVENT
    state = new_game(deck=(), relics=(relic,))
    assert state.relics == (relic,)
    assert RELICS[relic.key] is relic
    assert relic.key not in BOARD_GAME_RELIC_DECK
    assert relic.usable_as_payment is False
    assert any(token.kind == 147 for token in mechanic_tokens(relic))
