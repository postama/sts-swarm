"""Quick-start deck upgrades from the pinned Neow source."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, RunRegion, new_run,
                           resolve_neow_quick_start_upgrades)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.neow import NEOW_QUICK_START_UPGRADES


def _ready(target):
    strike = CARDS["BGStrike_G"]
    state = new_run((strike.key,) * 7, {strike.key: strike}, player_hp=10)
    return replace(state, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_quick_start_removal_resolved=True)


@pytest.mark.parametrize("target,count", ((RunRegion.CITY, 2),
                                          (RunRegion.BEYOND, 4),
                                          (RunRegion.ENDING, 6)))
def test_source_upgrade_counts_and_explicit_indices(target, count):
    state = _ready(target)
    assert NEOW_QUICK_START_UPGRADES[target].effect.amount == count
    chosen = tuple(range(count))
    upgraded = resolve_neow_quick_start_upgrades(state, chosen)
    assert upgraded.deck[:count] == (state.cards[state.deck[0]].upgrade.key,) * count
    assert upgraded.deck[count:] == state.deck[count:]
    assert upgraded.neow_quick_start_upgrades_resolved
    with pytest.raises(ValueError, match="completed removal choice"):
        resolve_neow_quick_start_upgrades(upgraded, chosen)
    with pytest.raises(ValueError, match="required number"):
        resolve_neow_quick_start_upgrades(state, chosen[:-1])


def test_fewer_eligible_cards_upgrade_all_and_pending_rewards_block():
    state = _ready(RunRegion.ENDING)
    state = replace(state, deck=state.deck[:2])
    upgraded = resolve_neow_quick_start_upgrades(state)
    assert upgraded.deck == (state.cards[state.deck[0]].upgrade.key,) * 2
    with pytest.raises(ValueError, match="resolve Neow removal rewards"):
        resolve_neow_quick_start_upgrades(replace(
            state, pending_normal_card_packs=1))


def test_upgrade_stage_uses_shared_effect_and_typed_quantity():
    ending = NEOW_QUICK_START_UPGRADES[RunRegion.ENDING]
    tokens = mechanic_tokens(ending)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.amount == math.log1p(6) for token in tokens)
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_UPGRADES.values())).shape == (3, 64)
