import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, INJURY, INNER_PEACE


@pytest.mark.parametrize("initial_stance", (Stance.NEUTRAL, Stance.WRATH))
def test_inner_peace_enters_calm_without_drawing(initial_stance):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = initial_stance
    state.hand = [INNER_PEACE.key]
    state.draw_pile = [INJURY.key] * 4
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.hand) == (Stance.CALM, 2, [])


@pytest.mark.parametrize(("card", "draw_count"), (
    (INNER_PEACE, 3), (INNER_PEACE.upgraded(), 4),
))
def test_inner_peace_draws_only_when_already_calm(card, draw_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.stance = Stance.CALM
    state.hand = [card.key]
    state.draw_pile = [INJURY.key] * 4
    played = step(state, PlayCard(0))
    assert (played.stance, played.energy, played.hand) == (
        Stance.CALM, 2, [INJURY.key] * draw_count)


def test_inner_peace_variants_encode_opposite_stance_conditions():
    for card in (INNER_PEACE, INNER_PEACE.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 72 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.CALM for token in tokens)
        assert any(token.kind == 76 and token.resource == Resource.PLAYER_STANCE
                   and token.stance == Stance.CALM for token in tokens)
        assert [token.effect_type for token in tokens if token.kind == 5] == [
            EffectType.DRAW_CARDS, EffectType.CHANGE_STANCE]
        assert any(token.kind == 5 and token.effect_type == EffectType.DRAW_CARDS
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.amount == math.log1p(
                       3 if card is INNER_PEACE else 4) for token in tokens)
