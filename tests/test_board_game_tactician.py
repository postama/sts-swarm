import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import DiscardCard, EffectType, EndTurn, PlayCard, Trigger, legal_actions, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, PREPARED, TACTICIAN


@pytest.mark.parametrize("key,energy_gain", (("BGTactician", 2), ("BGTactician+", 3)))
def test_tactician_exhausts_and_gains_energy_on_manual_discard(key, energy_gain):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [PREPARED.key, key]
    assert PlayCard(1) not in legal_actions(state)
    pending = step(state, PlayCard(0))
    assert legal_actions(pending) == (DiscardCard(0),)
    after = step(pending, DiscardCard(0))
    assert (after.energy, after.discard_pile, after.exhaust_pile) == (
        state.energy + energy_gain, [PREPARED.key], [key])


def test_tactician_end_turn_discard_does_not_grant_energy_or_exhaust():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [TACTICIAN.key]
    after = step(state, EndTurn())
    assert TACTICIAN.key not in after.exhaust_pile
    assert TACTICIAN.key in (*after.hand, *after.draw_pile, *after.discard_pile)


def test_tactician_is_registered_and_encodes_manual_discard_order():
    assert CARDS[TACTICIAN.key] is TACTICIAN
    assert CARDS[TACTICIAN.upgrade.key] is TACTICIAN.upgrade
    for card in (TACTICIAN, TACTICIAN.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.trigger == Trigger.MANUAL_DISCARD for token in tokens)
        assert [token.effect_type for token in tokens if token.effect_type] == [
            EffectType.EXHAUST_SELF_FROM_DISCARD, EffectType.GAIN_ENERGY]
