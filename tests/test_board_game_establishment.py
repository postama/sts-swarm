import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, ESTABLISHMENT, PROTECT
from spire_rl.game.content.board_game.powers import ESTABLISHMENT as ESTABLISHMENT_POWER


@pytest.mark.parametrize(("card", "discount", "cost"), (
    (ESTABLISHMENT, 1, 1), (ESTABLISHMENT.upgraded(), 2, 0),
))
def test_establishment_discount_starts_next_turn_for_retained_protect(card, discount, cost):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, PROTECT.key]
    played = step(state, PlayCard(0))
    assert played.pending_power_stacks[ESTABLISHMENT_POWER.key] == discount
    assert played.energy == 2
    next_turn = step(played, EndTurn())
    assert next_turn.hand == [PROTECT.key]
    assert next_turn.retained_hand_indices == {0}
    next_turn.energy = cost
    protected = step(next_turn, PlayCard(0))
    assert (protected.energy, protected.block) == (0, 3)


def test_establishment_card_encodes_power_timing_and_discount_amount():
    for card, amount in ((ESTABLISHMENT, 1), (ESTABLISHMENT.upgraded(), 2)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == pytest.approx(math.log1p(amount))
                   for token in tokens)
        assert any(token.kind == 90 for token in tokens)
        assert any(token.kind == 91 and token.resource == Resource.ENERGY
                   for token in tokens)
