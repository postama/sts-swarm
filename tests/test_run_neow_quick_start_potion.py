"""The source's fixed one-potion stage after the quick-start die."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, RunRegion,
                           claim_potion_reward, new_run,
                           offer_neow_quick_start_potion,
                           resolve_neow_quick_start_die,
                           resolve_neow_quick_start_transform,
                           skip_normal_card_pack, skip_potion_reward,
                           start_neow_quick_start_die,
                           start_neow_quick_start_opening)
from spire_rl.game.neow import NEOW_QUICK_START_POTION


@pytest.mark.parametrize("target", (RunRegion.CITY, RunRegion.BEYOND,
                                    RunRegion.ENDING))
def test_single_potion_after_all_die_rolls(target):
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT)
    state = start_neow_quick_start_opening(
        replace(state, neow_blessing_offered=True), target)
    while state.pending_normal_card_packs:
        state = skip_normal_card_pack(state)
    state = resolve_neow_quick_start_transform(state)
    with pytest.raises(ValueError, match="completed quick-start die"):
        offer_neow_quick_start_potion(state)
    state = start_neow_quick_start_die(state)
    while state.neow_die_rounds_remaining:
        state = resolve_neow_quick_start_die(replace(state, neow_die_face=6))
    offered = offer_neow_quick_start_potion(state)
    assert len(offered.pending_potion_rewards) == 1
    assert offered.neow_quick_start_potion_offered
    assert offered.potion_deck != state.potion_deck
    with pytest.raises(ValueError, match="completed quick-start die"):
        offer_neow_quick_start_potion(offered)
    assert len(claim_potion_reward(offered, 0).potions) == 1
    assert not skip_potion_reward(offered, 0).pending_potion_rewards


def test_potion_stage_waits_for_die_reward_and_has_typed_model_input():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT)
    state = replace(state, neow_blessing_offered=True,
                    neow_quick_start_target=RunRegion.CITY,
                    neow_quick_start_transform_resolved=True,
                    neow_die_started=True,
                    pending_event_relic_key=state.relic_deck[0])
    with pytest.raises(ValueError, match="resolve die rewards"):
        offer_neow_quick_start_potion(state)
    tokens = mechanic_tokens(NEOW_QUICK_START_POTION)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.GAIN_RANDOM_POTIONS]
    assert SemanticEntityEncoder()(NEOW_QUICK_START_POTION).shape == (64,)
