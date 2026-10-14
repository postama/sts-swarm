"""Run relics can upgrade a starter first, then a chosen card of one kind."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, CardTag, Effect, EffectType,
                           RelicDefinition, Resource, Target, Trigger,
                           activate_run_relic, new_run)
from spire_rl.game.content.board_game.cards import (BASH, CARDS, DEFEND_RED,
                                                      STRIKE_RED)

UPGRADE_ATTACKS = RelicDefinition("test-run-upgrades", (),
                                  run_active_effects=(
    Effect(EffectType.UPGRADE_FIRST_MASTER_DECK_CARD, 1, Target.SELF,
           required_card_tag=CardTag.STARTER_STRIKE),
    Effect(EffectType.UPGRADE_MASTER_DECK_CARDS, 1, Target.SELF,
           required_card_kind=CardKind.ATTACK),
), consumed_on_run_activation=True)


def test_run_relic_upgrades_first_starter_then_chosen_attack() -> None:
    run = new_run((DEFEND_RED.key, STRIKE_RED.key, BASH.key,
                   STRIKE_RED.key), CARDS, player_hp=10,
                  relics=(UPGRADE_ATTACKS,))
    result = activate_run_relic(run, 0, upgrade_card_indices=(2,))
    assert result.deck == (DEFEND_RED.key, STRIKE_RED.upgrade.key,
                           BASH.upgrade.key, STRIKE_RED.key)
    assert result.relics == ()
    assert run.deck[1] == STRIKE_RED.key


def test_no_starter_skips_first_effect_and_auto_upgrades_lone_attack() -> None:
    run = new_run((DEFEND_RED.key, BASH.key), CARDS, player_hp=10,
                  relics=(UPGRADE_ATTACKS,))
    result = activate_run_relic(run, 0)
    assert result.deck == (DEFEND_RED.key, BASH.upgrade.key)


def test_invalid_upgrade_choice_is_rejected_without_consuming_relic() -> None:
    run = new_run((STRIKE_RED.key, BASH.key, DEFEND_RED.key,
                   BASH.key), CARDS, player_hp=10,
                  relics=(UPGRADE_ATTACKS,))
    for choice in (None, (0,), (2,), (1, 3)):
        with pytest.raises(ValueError):
            activate_run_relic(run, 0, upgrade_card_indices=choice)
    assert run.relics == (UPGRADE_ATTACKS,)


def test_run_activation_encodes_timing_filters_and_consumption() -> None:
    tokens = mechanic_tokens(UPGRADE_ATTACKS)
    assert any(token.trigger == Trigger.RUN_RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_tag == CardTag.STARTER_STRIKE for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.card_kind == CardKind.ATTACK
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.kind == 160 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
