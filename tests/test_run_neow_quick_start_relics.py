"""Quick-start non-boss relics use the source's shared rotating deck."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, RunRegion, claim_event_relic, new_run,
                           next_neow_quick_start_relic,
                           start_neow_quick_start_relics)
from spire_rl.game.content.board_game.relics import (ANCHOR, BLOOD_VIAL,
                                                       BLUE_CANDLE, CALIPERS,
                                                       GREMLIN_HORN, HAPPY_FLOWER)
from spire_rl.game.neow import NEOW_QUICK_START_RELICS


RELICS = (ANCHOR, BLOOD_VIAL, BLUE_CANDLE, CALIPERS,
          GREMLIN_HORN, HAPPY_FLOWER)


def _ready(target):
    run = new_run((), {}, player_hp=10,
                  relic_deck=tuple(relic.key for relic in RELICS),
                  relic_catalog={relic.key: relic for relic in RELICS})
    return replace(run, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_quick_start_transform_resolved=True,
                   neow_die_started=True,
                   neow_quick_start_potion_offered=True)


@pytest.mark.parametrize("target,count", ((RunRegion.CITY, 2),
                                          (RunRegion.BEYOND, 4),
                                          (RunRegion.ENDING, 6)))
def test_relic_counts_and_sequential_claims(target, count):
    state = start_neow_quick_start_relics(_ready(target))
    assert state.neow_quick_start_relics_remaining == count - 1
    assert state.pending_event_relic_key == ANCHOR.key
    with pytest.raises(ValueError, match="previous Neow relic"):
        next_neow_quick_start_relic(state)
    with pytest.raises(ValueError, match="completed quick-start potion"):
        start_neow_quick_start_relics(state)
    for index in range(count):
        assert state.pending_event_relic_key == RELICS[index].key
        state = claim_event_relic(state)
        if index + 1 < count:
            state = next_neow_quick_start_relic(state)
    assert len(state.relics) == count
    assert state.neow_quick_start_relics_remaining == 0
    with pytest.raises(ValueError, match="no Neow quick-start relic"):
        next_neow_quick_start_relic(state)


def test_relic_stage_waits_for_potion_and_encodes_count():
    state = _ready(RunRegion.CITY)
    assert state.potion_catalog is not None
    pending = next(iter(state.potion_catalog.values()))
    with pytest.raises(ValueError, match="resolve Neow potion"):
        start_neow_quick_start_relics(replace(
            state, pending_potion_rewards=(pending,)))
    reward = NEOW_QUICK_START_RELICS[RunRegion.ENDING]
    tokens = mechanic_tokens(reward)
    assert reward.count == 6
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.GAIN_RANDOM_RELIC]
    assert any(token.kind == 241 and token.amount == math.log1p(6)
               for token in tokens)
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_RELICS.values())).shape == (3, 64)
