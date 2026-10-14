"""Astrolabe immediately upgrades three eligible physical cards."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, Resource, Trigger, equip_relic, new_run
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_RED,
                                                      PARASITE, STRIKE_RED)
from spire_rl.game.content.board_game.relics import ASTROLABE, RELICS


def test_astrolabe_upgrades_three_chosen_cards_then_is_discarded() -> None:
    state = new_run((STRIKE_RED.key, DEFEND_RED.key, STRIKE_RED.key,
                     PARASITE.key, DEFEND_RED.key), CARDS, player_hp=10)
    result = equip_relic(state, ASTROLABE, upgrade_card_indices=(0, 2, 4))
    assert result.deck == (STRIKE_RED.upgrade.key, DEFEND_RED.key,
                           STRIKE_RED.upgrade.key, PARASITE.key,
                           DEFEND_RED.upgrade.key)
    assert result.relics == ()
    assert state.deck[0] == STRIKE_RED.key


def test_astrolabe_auto_upgrades_all_when_fewer_than_three_eligible() -> None:
    state = new_run((PARASITE.key, DEFEND_RED.key), CARDS, player_hp=10)
    result = equip_relic(state, ASTROLABE)
    assert result.deck == (PARASITE.key, DEFEND_RED.upgrade.key)


def test_astrolabe_encoder_carries_upgrade_count_and_resource() -> None:
    assert RELICS[ASTROLABE.key] is ASTROLABE
    tokens = mechanic_tokens(ASTROLABE)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 152 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
