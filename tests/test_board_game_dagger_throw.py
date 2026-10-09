import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DAGGER_THROW


@pytest.mark.parametrize("key,damage", (("BGDaggerThrow", 2), ("BGDaggerThrow+", 3)))
def test_dagger_throw_damages_draws_then_chooses_discard(key, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [key, "BGDefend_G"]
    state.draw_pile = ["BGStrike_G"]
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.hand, pending.pending_discard_count) == (
        10 - damage, ["BGDefend_G", "BGStrike_G"], 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    after = step(pending, DiscardCard(1))
    assert (after.hand, after.discard_pile) == (
        ["BGDefend_G"], [key, "BGStrike_G"])


def test_dagger_throw_is_registered_and_encodes_order():
    assert CARDS[DAGGER_THROW.key] is DAGGER_THROW
    assert CARDS[DAGGER_THROW.upgrade.key] is DAGGER_THROW.upgrade
    for card in (DAGGER_THROW, DAGGER_THROW.upgrade):
        assert [token.effect_type for token in mechanic_tokens(card) if token.effect_type] == [
            EffectType.DEAL_DAMAGE, EffectType.DRAW_CARDS,
            EffectType.DISCARD_CHOSEN_HAND]
