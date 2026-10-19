"""Quick-start post-chest removal choices from the pinned Neow source."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, RunRegion, new_run,
                           resolve_neow_quick_start_removal)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.neow import NEOW_QUICK_START_REMOVAL


def _ready(target):
    strike = CARDS["BGStrike_G"]
    injury = CARDS["BGInjury"]
    defend = CARDS["BGDefend_G"]
    state = new_run((strike.key, injury.key, defend.key),
                    {card.key: card for card in (strike, injury, defend)},
                    player_hp=10)
    return replace(state, neow_blessing_offered=True,
                   neow_quick_start_target=target,
                   neow_boss_relic_stage_started=True,
                   neow_quick_start_later_cards_started=True)


@pytest.mark.parametrize("target,choices", ((RunRegion.CITY, (0,)),
                                           (RunRegion.BEYOND, (1, 0)),
                                           (RunRegion.ENDING, (2, 1, 0))))
def test_source_removal_menu_and_one_time_skip(target, choices):
    state = _ready(target)
    assert NEOW_QUICK_START_REMOVAL[target].choices == choices
    skipped = resolve_neow_quick_start_removal(state, 0)
    assert skipped.deck == state.deck
    assert skipped.neow_quick_start_removal_resolved
    with pytest.raises(ValueError, match="completed later card packs"):
        resolve_neow_quick_start_removal(skipped, 0)
    with pytest.raises(ValueError, match="invalid Neow quick-start removal"):
        resolve_neow_quick_start_removal(state, max(choices) + 1)
    with pytest.raises(ValueError, match="skipping removal"):
        resolve_neow_quick_start_removal(state, 0, (0,))


def test_one_or_two_removals_can_include_a_purgeable_curse():
    state = _ready(RunRegion.ENDING)
    one = resolve_neow_quick_start_removal(state, 1, (1,))
    assert one.deck == ("BGStrike_G", "BGDefend_G")
    two = resolve_neow_quick_start_removal(state, 2, (0, 1))
    assert two.deck == ("BGDefend_G",)
    city = _ready(RunRegion.CITY)
    with pytest.raises(ValueError, match="invalid Neow quick-start removal"):
        resolve_neow_quick_start_removal(city, 1, (1,))


def test_removal_waits_for_later_card_packs_and_has_typed_choices():
    state = _ready(RunRegion.BEYOND)
    with pytest.raises(ValueError, match="resolve later card rewards"):
        resolve_neow_quick_start_removal(
            replace(state, pending_normal_card_packs=1), 1, (1,))
    tokens = mechanic_tokens(NEOW_QUICK_START_REMOVAL[RunRegion.ENDING])
    assert [token.amount for token in tokens if token.kind == 245] == [
        math.log1p(2), math.log1p(1), 0]
    assert {token.effect_type for token in tokens if token.effect_type} == {
        EffectType.REMOVE_MASTER_DECK_CARDS}
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_REMOVAL.values())).shape == (3, 64)
