import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, ReplayCard, Resource,
                           new_game, step)
from spire_rl.game.content.board_game.cards import BURST, CARDS, OUTMANEUVER


@pytest.mark.parametrize("card,gain", ((OUTMANEUVER, 2), (OUTMANEUVER.upgrade, 3)))
def test_outmaneuver_only_grants_energy_after_being_retained(card, gain):
    fresh = new_game(deck=(card.key,), cards=CARDS, hand_size=1, enemy_attack=0)
    played_fresh = step(fresh, PlayCard(0))
    assert played_fresh.energy == fresh.energy
    retained = step(fresh, EndTurn())
    assert retained.hand == [card.key]
    assert retained.retained_hand_indices == {0}
    played_retained = step(retained, PlayCard(0))
    assert played_retained.energy == retained.energy + gain
    assert played_retained.discard_pile == [card.key]


def test_outmaneuver_registered_and_encodes_retain_condition():
    assert CARDS[OUTMANEUVER.key] is OUTMANEUVER
    assert CARDS[OUTMANEUVER.upgrade.key] is OUTMANEUVER.upgrade
    for card, gain in ((OUTMANEUVER, 2), (OUTMANEUVER.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.kind == 8 for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ENERGY and
                   token.resource == Resource.ENERGY and
                   token.retained_last_turn_condition == 1 and
                   token.amount == math.log1p(gain) for token in tokens)


@pytest.mark.parametrize("card,gain", ((OUTMANEUVER, 2), (OUTMANEUVER.upgrade, 3)))
@pytest.mark.parametrize("retained", (False, True))
def test_outmaneuver_rechecks_retained_condition_when_burst_replays_it(card, gain, retained):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.energy = 0
    state.hand = [BURST.upgrade.key, card.key]
    state.retained_hand_indices = {1} if retained else set()
    burst = step(state, PlayCard(0))
    first = step(burst, PlayCard(0))
    assert first.pending_skill_replay == card.key
    assert first.energy == (gain if retained else 0)
    replayed = step(first, ReplayCard())
    assert replayed.energy == (2 * gain if retained else 0)
    assert replayed.pending_skill_replay is None
