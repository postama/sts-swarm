import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAZED, OVERCLOCK


def test_overclock_draws_two_and_adds_dazed_to_discard():
    state = new_game(deck=(OVERCLOCK.key,) * 3, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.energy, len(result.hand)) == (3, 2)
    assert result.discard_pile == [DAZED.key, OVERCLOCK.key]


def test_upgraded_overclock_draws_three():
    upgraded = OVERCLOCK.upgraded()
    state = new_game(deck=(upgraded.key,) * 4, cards=CARDS, hand_size=1)
    result = step(state, PlayCard(0))
    assert len(result.hand) == 3
    assert result.discard_pile == [DAZED.key, upgraded.key]


def test_overclock_draw_shuffle_precedes_new_dazed_in_discard():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [OVERCLOCK.key]
    state.draw_pile = ["BGStrike_B"]
    state.discard_pile = ["BGDefend_B"]

    result = step(state, PlayCard(0))

    assert set(result.hand) == {"BGStrike_B", "BGDefend_B"}
    assert result.discard_pile == [DAZED.key, OVERCLOCK.key]


def test_overclock_encoder_orders_draw_before_dazed_discard():
    effects = [token for token in mechanic_tokens(OVERCLOCK)
               if token.effect_type]
    assert [token.effect_type for token in effects] == [
        EffectType.DRAW_CARDS, EffectType.ADD_TO_DISCARD]
    assert effects[0].amount == math.log1p(2)
    assert effects[0].resource == Resource.DRAW_PILE_CARDS
