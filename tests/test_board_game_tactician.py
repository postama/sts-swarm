from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardCard, EffectType, EndTurn, PlayCard,
                           Resource, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, PREPARED,
                                                    STORM_OF_STEEL, TACTICIAN)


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


def test_two_tacticians_discarded_together_exhaust_and_gain_capped_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [STORM_OF_STEEL.key, TACTICIAN.key, TACTICIAN.upgrade.key]
    result = step(state, PlayCard(0, hand_indices=(0, 1)))
    assert result.exhaust_pile == [TACTICIAN.key, TACTICIAN.upgrade.key]
    assert result.discard_pile == [STORM_OF_STEEL.key]
    assert (result.energy, result.shivs) == (6, 2)

    for card, gain in ((TACTICIAN, 2), (TACTICIAN.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_ENERGY and
                   token.resource == Resource.ENERGY and
                   token.amount == log1p(gain) for token in tokens)
