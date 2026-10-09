import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, PlayCard, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SURVIVOR


@pytest.mark.parametrize("key,block", (("BGSurvivor", 2), ("BGSurvivor+", 3)))
def test_survivor_gains_block_then_discards_chosen_hand_card(key, block):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [key, "BGStrike_G", "BGDefend_G"]
    pending = step(state, PlayCard(0))
    assert (pending.block, pending.hand, pending.pending_discard_count) == (
        block, ["BGStrike_G", "BGDefend_G"], 1)
    assert legal_actions(pending) == (DiscardCard(0), DiscardCard(1))
    after = step(pending, DiscardCard(0))
    assert (after.hand, after.discard_pile) == (["BGDefend_G"], [key, "BGStrike_G"])


def test_survivor_with_no_other_hand_card_keeps_block():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SURVIVOR.key]
    after = step(state, PlayCard(0))
    assert (after.block, after.pending_discard_count) == (2, 0)


def test_survivor_is_registered_and_encodes_order():
    assert CARDS[SURVIVOR.key] is SURVIVOR
    assert CARDS[SURVIVOR.upgrade.key] is SURVIVOR.upgrade
    for card in (SURVIVOR, SURVIVOR.upgrade):
        assert [token.effect_type for token in mechanic_tokens(card) if token.effect_type] == [
            EffectType.GAIN_BLOCK, EffectType.DISCARD_CHOSEN_HAND]
