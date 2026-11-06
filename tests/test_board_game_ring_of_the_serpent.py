from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, Target, new_game,
                           step)
from spire_rl.game.content.board_game.cards import STRIKE_GREEN
from spire_rl.game.content.board_game.relics import RING_OF_THE_SERPENT


def test_ring_of_the_serpent_increases_each_turn_hand_size():
    state = new_game(deck=(STRIKE_GREEN.key,) * 5, cards={STRIKE_GREEN.key: STRIKE_GREEN},
                     hand_size=2, relics=(RING_OF_THE_SERPENT,))
    assert (state.hand_size, len(state.hand)) == (3, 3)
    next_turn = step(state, EndTurn())
    assert (next_turn.hand_size, len(next_turn.hand)) == (3, 3)


def test_ring_of_the_serpent_encodes_one_extra_card_in_opening_and_later_hands():
    tokens = mechanic_tokens(RING_OF_THE_SERPENT)
    assert any(token.effect_type == EffectType.INCREASE_HAND_SIZE
               and token.target == Target.SELF
               and token.amount == log1p(1) for token in tokens)
