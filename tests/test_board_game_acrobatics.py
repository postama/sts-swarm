from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, Resource, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import ACROBATICS, CARDS


@pytest.mark.parametrize("key,draw_count", (("BGAcrobatics", 3), ("BGAcrobatics+", 4)))
def test_acrobatics_draws_then_chooses_one_card_to_discard(key, draw_count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key, "BGDefend_G"]
    state.draw_pile = ["BGStrike_G"] * draw_count
    pending = step(state, PlayCard(0))
    assert (pending.energy, pending.hand, pending.pending_discard_count) == (
        state.energy - 1, ["BGDefend_G"] + ["BGStrike_G"] * draw_count, 1)
    assert len(legal_actions(pending)) == draw_count + 1
    assert DiscardCard(draw_count) in legal_actions(pending)
    after = step(pending, DiscardCard(draw_count))
    assert (after.hand, after.discard_pile, after.pending_discard_count) == (
        ["BGDefend_G"] + ["BGStrike_G"] * (draw_count - 1),
        [key, "BGStrike_G"], 0)


def test_acrobatics_is_registered_and_encodes_draw_discard_order():
    assert CARDS[ACROBATICS.key] is ACROBATICS
    assert CARDS[ACROBATICS.upgrade.key] is ACROBATICS.upgrade
    for card, draw_count in ((ACROBATICS, 3), (ACROBATICS.upgrade, 4)):
        tokens = mechanic_tokens(card)
        effects = [token for token in tokens if token.effect_type]
        assert [token.effect_type for token in effects] == [
            EffectType.DRAW_CARDS, EffectType.DISCARD_CHOSEN_HAND]
        assert [token.resource for token in effects] == [
            Resource.DRAW_PILE_CARDS, Resource.HAND_CARDS]
        assert [token.amount for token in effects] == [log1p(draw_count), log1p(1)]
