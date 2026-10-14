"""Whetstone upgrades one starter Strike and a chosen Attack, then is discarded."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, CardTag, EffectType, Resource, Trigger,
                           activate_run_relic, new_run)
from spire_rl.game.content.board_game.cards import (BASH, CARDS, DEFEND_RED,
                                                      STRIKE_RED)
from spire_rl.game.content.board_game.relics import RELICS, WHETSTONE


def test_whetstone_upgrades_first_strike_then_chosen_attack() -> None:
    state = new_run((DEFEND_RED.key, STRIKE_RED.key, BASH.key,
                     STRIKE_RED.key), CARDS, player_hp=10,
                    relics=(WHETSTONE,))
    result = activate_run_relic(state, 0, upgrade_card_indices=(2,))
    assert result.deck == (DEFEND_RED.key, STRIKE_RED.upgrade.key,
                           BASH.upgrade.key, STRIKE_RED.key)
    assert result.relics == ()
    assert state.deck[1] == STRIKE_RED.key


def test_whetstone_without_starter_auto_upgrades_only_attack() -> None:
    state = new_run((DEFEND_RED.key, BASH.key), CARDS,
                    player_hp=10, relics=(WHETSTONE,))
    result = activate_run_relic(state, 0)
    assert result.deck == (DEFEND_RED.key, BASH.upgrade.key)


def test_whetstone_model_input_identifies_filters_and_one_use() -> None:
    assert RELICS[WHETSTONE.key] is WHETSTONE
    tokens = mechanic_tokens(WHETSTONE)
    assert any(token.trigger == Trigger.RUN_RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
               and token.card_tag == CardTag.STARTER_STRIKE
               and token.resource == Resource.MASTER_DECK_CARDS
               for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.card_kind == CardKind.ATTACK for token in tokens)
    assert any(token.kind == 160 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
