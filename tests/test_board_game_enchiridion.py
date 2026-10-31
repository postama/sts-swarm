"""Pinned source: relics/BGEnchiridion.java and English relic text."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Resource, Trigger, claim_rare_card_choice,
                           equip_relic, new_run, skip_rare_card_choice)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import ENCHIRIDION, RELICS


def test_enchiridion_previews_five_then_discards_and_grants_one_card():
    deck = ("BGFeed", "BGOffering", "BGImpervious", "BGBarricade",
            "BGJuggernaut", "BGExhume")
    run = new_run((), {}, player_hp=10, rare_reward_deck=deck)
    offered = equip_relic(run, ENCHIRIDION)
    assert offered.pending_rare_card_options == deck[:5]
    assert offered.rare_reward_deck == ("BGExhume",) + deck[:5]
    assert ENCHIRIDION not in offered.relics
    claimed = claim_rare_card_choice(offered, 2)
    assert claimed.deck == ("BGImpervious",)
    assert claimed.cards["BGImpervious"] is CARDS["BGImpervious"]
    assert "BGImpervious" not in claimed.rare_reward_deck
    assert run.deck == ()


def test_enchiridion_keeps_unique_preview_when_five_draws_repeat():
    run = new_run((), {}, player_hp=10,
                  rare_reward_deck=("BGFeed", "BGOffering"))
    offered = equip_relic(run, ENCHIRIDION)
    assert offered.pending_rare_card_options == ("BGFeed", "BGOffering")
    assert offered.rare_reward_deck == ("BGOffering", "BGFeed")


def test_enchiridion_requires_one_of_its_rare_cards():
    run = new_run((), {}, player_hp=10,
                  rare_reward_deck=("BGFeed", "BGOffering"))
    offered = equip_relic(run, ENCHIRIDION)
    assert offered.pending_rare_card_must_choose
    with pytest.raises(ValueError, match="requires a choice"):
        skip_rare_card_choice(offered)
    claimed = claim_rare_card_choice(offered, 0)
    assert claimed.deck == ("BGFeed",)
    assert not claimed.pending_rare_card_must_choose


def test_enchiridion_encoder_exposes_offer_size_and_deck_effect():
    assert RELICS[ENCHIRIDION.key] is ENCHIRIDION
    assert ENCHIRIDION.consumed_on_equip
    tokens = mechanic_tokens(ENCHIRIDION)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_RARE_CARD_CHOICE
               and token.resource == Resource.RARE_REWARD_CARDS
               and token.amount == math.log1p(5) for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_RARE_CARD_CHOICE
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert any(token.kind == 310 and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
