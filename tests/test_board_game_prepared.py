import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, DiscardCards, EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PREPARED


@pytest.mark.parametrize("key,count", (("BGPrepared", 1), ("BGPrepared+", 2)))
def test_prepared_draws_and_discards_equal_number(key, count):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key, "BGDefend_G"]
    state.draw_pile = ["BGStrike_G"] * count
    pending = step(state, PlayCard(0))
    assert (pending.energy, pending.hand, pending.pending_discard_count) == (
        state.energy, ["BGDefend_G"] + ["BGStrike_G"] * count, count)
    action = (DiscardCard(1) if count == 1 else
              DiscardCards(tuple(range(1, count + 1))))
    assert action in legal_actions(pending)
    pending = step(pending, action)
    assert (pending.hand, pending.discard_pile, pending.pending_discard_count) == (
        ["BGDefend_G"], [key] + ["BGStrike_G"] * count, 0)


def test_prepared_is_registered_and_encodes_both_counts():
    assert CARDS[PREPARED.key] is PREPARED
    assert CARDS[PREPARED.upgrade.key] is PREPARED.upgrade
    for card, count in ((PREPARED, 1), (PREPARED.upgrade, 2)):
        assert [effect.amount for effect in card.effects] == [count, count]
        assert [token.effect_type for token in mechanic_tokens(card) if token.effect_type] == [
            EffectType.DRAW_CARDS, EffectType.DISCARD_CHOSEN_HAND]
