import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Target, UsePotion, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.potions import POTIONS, SWIFT_POTION


def test_swift_potion_is_consumed_and_applies_its_effect():
    state = new_game(deck=(STRIKE_RED.key,) * 4, cards=CARDS, hand_size=1, potions=(SWIFT_POTION,))
    result = step(state, UsePotion(0))
    assert len(result.hand) == 4
    assert result.potions == []


def test_swift_potion_respects_no_draw_and_encodes_three_cards():
    state = new_game(deck=(STRIKE_RED.key,) * 4, cards=CARDS,
                     hand_size=1, potions=(SWIFT_POTION,))
    state.no_draw = True
    before_hand = state.hand.copy()
    before_draw = state.draw_pile.copy()
    after = step(state, UsePotion(0))
    assert after.hand == before_hand
    assert after.draw_pile == before_draw
    assert after.potions == []
    assert POTIONS[SWIFT_POTION.key] is SWIFT_POTION
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.target == Target.SELF
               and token.amount == math.log1p(3)
               for token in mechanic_tokens(SWIFT_POTION))
