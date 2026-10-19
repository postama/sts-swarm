"""Quick-start rare rewards use separate physical three-card offers."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, RunRegion,
                           claim_rare_card_choice, new_run,
                           next_neow_quick_start_rare_card_round,
                           skip_neow_quick_start_rare_card_choice,
                           start_neow_quick_start_rare_cards)
from spire_rl.game.neow import NEOW_QUICK_START_RARE_CARDS


def _ready(target):
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT,
                    rare_reward_deck=("BGAdrenaline", "BGDoppelganger",
                                      "BGStormOfSteel", "BGBurst",
                                      "BGWraithForm", "BGUnload"))
    return replace(state, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_quick_start_transform_resolved=True,
                   neow_die_started=True,
                   neow_quick_start_potion_offered=True,
                   neow_quick_start_relics_started=True)


@pytest.mark.parametrize("target,rounds", ((RunRegion.CITY, 1),
                                           (RunRegion.BEYOND, 2),
                                           (RunRegion.ENDING, 2)))
def test_rare_offer_counts_and_physical_claim(target, rounds):
    state = start_neow_quick_start_rare_cards(_ready(target))
    assert state.pending_rare_card_options == (
        "BGAdrenaline", "BGDoppelganger", "BGStormOfSteel")
    assert state.neow_quick_start_rare_rounds_remaining == rounds - 1
    message = ("previous Neow rare choice" if rounds > 1
               else "no Neow quick-start rare")
    with pytest.raises(ValueError, match=message):
        next_neow_quick_start_rare_card_round(state)
    claimed = claim_rare_card_choice(state, 0)
    assert claimed.deck == ("BGAdrenaline",)
    assert "BGAdrenaline" not in claimed.rare_reward_deck
    if rounds > 1:
        second = next_neow_quick_start_rare_card_round(claimed)
        assert second.pending_rare_card_options == (
            "BGBurst", "BGWraithForm", "BGUnload")
        skipped = skip_neow_quick_start_rare_card_choice(second)
        assert skipped.deck == claimed.deck
        assert skipped.rare_reward_deck == second.rare_reward_deck
        with pytest.raises(ValueError, match="no Neow quick-start rare"):
            next_neow_quick_start_rare_card_round(skipped)


def test_rare_stage_waits_for_relic_and_encodes_offer_size_and_rounds():
    state = _ready(RunRegion.CITY)
    with pytest.raises(ValueError, match="resolve relic rewards"):
        start_neow_quick_start_rare_cards(replace(
            state, pending_event_relic_key=state.relic_deck[0]))
    reward = NEOW_QUICK_START_RARE_CARDS[RunRegion.BEYOND]
    tokens = mechanic_tokens(reward)
    assert [token.effect_type for token in tokens if token.effect_type] == [
        EffectType.OFFER_RARE_CARD_CHOICE] * 2
    assert any(token.kind == 242 and token.amount == math.log1p(2)
               for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_RARE_CARD_CHOICE
               and token.amount == math.log1p(3) for token in tokens)
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_RARE_CARDS.values())).shape == (3, 64)
