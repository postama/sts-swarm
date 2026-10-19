"""Pinned Sealed Deck daily entry draws 30 unique cards and chooses ten."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, CardRarity, DailyModifier, Resource,
                           RunMode, choose_neow_daily_sealed_cards,
                           finish_neow_daily_blessing, new_run,
                           start_neow_daily_blessing)
from spire_rl.game.neow import NEOW_DAILY_SEALED_DECK, NeowDailyBlessing
from spire_rl.game.normal_reward_deck import draw_normal_offer
from spire_rl.game.rare_reward_deck import draw_rare_offer


def _sealed_run():
    return new_run((), {}, player_hp=10, character=BoardGameClass.IRONCLAD,
                   run_mode=RunMode.DAILY,
                   daily_modifiers=frozenset({DailyModifier.SEALED_DECK}))


def test_sealed_offer_rotates_every_attempt_and_acquires_ten_choices():
    state = _sealed_run()
    rolls = (CardRarity.COMMON,) * 100
    offered = start_neow_daily_blessing(state, sealed_rarity_rolls=rolls)
    assert len(offered.neow_daily_sealed_options) == 30
    assert len(set(offered.neow_daily_sealed_options)) == 30
    assert offered.deck == ()
    drawn = []
    normal, rare = state.normal_reward_deck, state.rare_reward_deck
    while len(drawn) < 30:
        card, normal, rare = draw_normal_offer(normal, rare, 1)
        if card[0] not in drawn:
            drawn.append(card[0])
    assert offered.neow_daily_sealed_options == tuple(drawn)
    assert offered.normal_reward_deck == normal
    assert offered.rare_reward_deck == rare
    with pytest.raises(ValueError, match="resolve daily Neow rewards"):
        finish_neow_daily_blessing(offered)
    selected = choose_neow_daily_sealed_cards(offered, tuple(range(10)))
    assert selected.deck == tuple(drawn[:10])
    assert selected.neow_daily_sealed_options == ()
    assert selected.normal_reward_deck == normal
    assert selected.rare_reward_deck == rare
    assert finish_neow_daily_blessing(selected).neow_daily_blessing_resolved


def test_sealed_rejects_missing_or_invalid_outcomes_and_selection():
    state = _sealed_run()
    with pytest.raises(ValueError, match="rarity chance outcomes"):
        start_neow_daily_blessing(state)
    with pytest.raises(ValueError, match="30 unique"):
        start_neow_daily_blessing(state,
                                  sealed_rarity_rolls=(CardRarity.COMMON,))
    with pytest.raises(ValueError, match="rarity outcome"):
        start_neow_daily_blessing(state,
                                  sealed_rarity_rolls=(CardRarity.CURSE,))
    offered = start_neow_daily_blessing(
        state, sealed_rarity_rolls=(CardRarity.COMMON,) * 100)
    with pytest.raises(ValueError, match="ten distinct"):
        choose_neow_daily_sealed_cards(offered, (0,) * 10)
    with pytest.raises(ValueError, match="ten distinct"):
        choose_neow_daily_sealed_cards(offered, tuple(range(9)))
    with pytest.raises(ValueError, match="ten distinct"):
        choose_neow_daily_sealed_cards(offered, tuple(range(9)) + (30,))


def test_sealed_rare_roll_uses_rotating_rare_deck():
    state = _sealed_run()
    rare, rotated = draw_rare_offer(state.rare_reward_deck, 1)
    offered = start_neow_daily_blessing(
        state, sealed_rarity_rolls=(CardRarity.RARE,)
        + (CardRarity.COMMON,) * 100)
    assert offered.neow_daily_sealed_options[0] == rare[0]
    assert offered.rare_reward_deck != state.rare_reward_deck
    assert rare[0] == state.rare_reward_deck[0]
    assert rotated[0] == state.rare_reward_deck[1]


def test_sealed_mechanics_expose_both_physical_pools_and_choice_size():
    tokens = mechanic_tokens(NEOW_DAILY_SEALED_DECK)
    assert any(token.resource == Resource.NORMAL_REWARD_CARDS
               and token.amount == math.log1p(30) for token in tokens)
    assert any(token.resource == Resource.RARE_REWARD_CARDS for token in tokens)
    assert any(token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(10) for token in tokens)
    assert SemanticEntityEncoder()(NEOW_DAILY_SEALED_DECK).shape == (64,)


def test_daily_blessing_encoder_includes_sealed_choice_mechanics():
    blessing = NeowDailyBlessing(modifiers=frozenset({DailyModifier.SEALED_DECK}))
    tokens = mechanic_tokens(blessing)
    assert any(token.kind == 270 and token.resource == Resource.NORMAL_REWARD_CARDS
               and token.amount == math.log1p(30) for token in tokens)
    assert any(token.kind == 271 and token.resource == Resource.RARE_REWARD_CARDS
               for token in tokens)
    assert any(token.kind == 272 and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(10) for token in tokens)
    assert SemanticEntityEncoder()(blessing).shape == (64,)
