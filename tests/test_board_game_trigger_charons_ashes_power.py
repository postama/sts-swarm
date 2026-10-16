"""Charon's Ashes marker closes on a manually played card or turn end."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, TRIGGER_CHARONS_ASHES
from spire_rl.game.engine import _resolve


CARD = CardDefinition("ashes_window_card_fixture", 0, ())


def test_charons_ashes_window_is_removed_by_manual_card_play():
    state = new_game(deck=(), cards={CARD.key: CARD})
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=TRIGGER_CHARONS_ASHES))
    state.hand = [CARD.key]
    result = step(state, PlayCard(0))
    assert TRIGGER_CHARONS_ASHES.key not in result.power_stacks
    assert POWERS[TRIGGER_CHARONS_ASHES.key] is TRIGGER_CHARONS_ASHES


def test_charons_ashes_window_expires_after_turn():
    state = new_game(deck=())
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=TRIGGER_CHARONS_ASHES))
    result = step(state, EndTurn())
    assert TRIGGER_CHARONS_ASHES.key not in result.power_stacks
    tokens = mechanic_tokens(TRIGGER_CHARONS_ASHES)
    assert {token.kind for token in tokens} >= {54, 185}
