"""Normal card packs following the quick-start boss chest."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, RunRegion,
                           claim_normal_card_choice, new_run,
                           open_normal_card_pack, skip_normal_card_pack,
                           start_neow_quick_start_later_cards)
from spire_rl.game.neow import NEOW_QUICK_START_LATER_CARDS


def _ready(target):
    run = new_run((), {}, player_hp=10,
                  character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy",
                                      "BGDodgeAndRoll", "BGDeflect",
                                      "BGAccuracy", "BGDodgeAndRoll"),
                  rare_reward_deck=("BGAdrenaline", "BGDoppelganger",
                                    "BGStormOfSteel"))
    return replace(run, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_boss_relic_stage_started=True)


@pytest.mark.parametrize("target,count", ((RunRegion.CITY, 0),
                                          (RunRegion.BEYOND, 3),
                                          (RunRegion.ENDING, 5)))
def test_post_chest_card_pack_count_and_physical_choices(target, count):
    state = _ready(target)
    opened = start_neow_quick_start_later_cards(state)
    assert opened.neow_quick_start_later_cards_started
    assert opened.pending_normal_card_packs == count
    assert opened.normal_reward_deck == state.normal_reward_deck
    with pytest.raises(ValueError, match="completed boss chest"):
        start_neow_quick_start_later_cards(opened)
    if count:
        first = open_normal_card_pack(opened)
        assert first.pending_normal_card_options == (
            "BGDeflect", "BGAccuracy", "BGDodgeAndRoll")
        claimed = claim_normal_card_choice(first, 0)
        assert claimed.deck == ("BGDeflect",)
        assert claimed.pending_normal_card_packs == count - 1
        while claimed.pending_normal_card_packs:
            claimed = skip_normal_card_pack(claimed)
        assert claimed.pending_normal_card_packs == 0
    assert state.pending_normal_card_packs == 0


def test_post_chest_cards_wait_for_pending_reward_and_encode_zero_count():
    state = _ready(RunRegion.CITY)
    with pytest.raises(ValueError, match="resolve boss relic rewards"):
        start_neow_quick_start_later_cards(replace(
            state, pending_boss_relic_options=(state.boss_relic_deck[0],)))
    assert NEOW_QUICK_START_LATER_CARDS[RunRegion.CITY].effect is None
    tokens = mechanic_tokens(NEOW_QUICK_START_LATER_CARDS[RunRegion.CITY])
    assert any(token.kind == 243 and token.amount == 0 for token in tokens)
    beyond = mechanic_tokens(NEOW_QUICK_START_LATER_CARDS[RunRegion.BEYOND])
    assert any(token.kind == 243 and token.amount == math.log1p(3)
               for token in beyond)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.amount == math.log1p(3) for token in beyond)
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_LATER_CARDS.values())).shape == (3, 64)
