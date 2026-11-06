from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import STRIKE_GREEN
from spire_rl.game.content.board_game.relics import SNAKE_RING


def test_ring_of_the_snake_draws_two_extra_at_combat_start():
    state = new_game(deck=(STRIKE_GREEN.key,) * 5, cards={STRIKE_GREEN.key: STRIKE_GREEN},
                     hand_size=2, relics=(SNAKE_RING,))
    assert (len(state.hand), len(state.draw_pile)) == (4, 1)
    assert state.hand_size == 2
    next_turn = step(state, EndTurn())
    assert len(next_turn.hand) == 2


def test_ring_of_the_snake_encodes_two_combat_start_draws():
    tokens = mechanic_tokens(SNAKE_RING)
    assert any(token.trigger == Trigger.COMBAT_START for token in tokens)
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.target == Target.SELF
               and token.amount == log1p(2) for token in tokens)
