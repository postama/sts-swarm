"""War Paint upgrades one starter Defend and a chosen Skill, then is discarded."""

from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, CardTag, EffectType, Resource, Trigger,
                           activate_run_relic, new_run)
from spire_rl.game.content.board_game.cards import (BASH, CARDS, DEFEND_RED,
                                                      SHRUG_IT_OFF)
from spire_rl.game.content.board_game.relics import RELICS, WAR_PAINT


def test_war_paint_upgrades_first_defend_then_chosen_skill() -> None:
    state = new_run((DEFEND_RED.key, DEFEND_RED.key, SHRUG_IT_OFF.key,
                     BASH.key), CARDS, player_hp=10, relics=(WAR_PAINT,))
    result = activate_run_relic(state, 0, upgrade_card_indices=(2,))
    assert result.deck == (DEFEND_RED.upgrade.key, DEFEND_RED.key,
                           SHRUG_IT_OFF.upgrade.key, BASH.key)
    assert result.relics == ()
    assert state.deck[0] == DEFEND_RED.key


def test_war_paint_without_starter_auto_upgrades_only_skill() -> None:
    state = new_run((BASH.key, SHRUG_IT_OFF.key), CARDS,
                    player_hp=10, relics=(WAR_PAINT,))
    result = activate_run_relic(state, 0)
    assert result.deck == (BASH.key, SHRUG_IT_OFF.upgrade.key)


def test_war_paint_does_not_upgrade_the_same_starter_defend_twice() -> None:
    state = new_run((DEFEND_RED.key,), CARDS, player_hp=10,
                    relics=(WAR_PAINT,))
    result = activate_run_relic(state, 0)
    assert result.deck == (DEFEND_RED.upgrade.key,)
    assert result.relics == ()


def test_war_paint_model_input_identifies_filters_and_one_use() -> None:
    assert RELICS[WAR_PAINT.key] is WAR_PAINT
    tokens = mechanic_tokens(WAR_PAINT)
    assert any(token.trigger == Trigger.RUN_RELIC_ACTIVATE for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_FIRST_MASTER_DECK_CARD
               and token.card_tag == CardTag.STARTER_DEFEND
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.amount == log1p(1)
               for token in tokens)
    assert any(token.effect_type == EffectType.UPGRADE_MASTER_DECK_CARDS
               and token.card_kind == CardKind.SKILL
               and token.amount == log1p(1) for token in tokens)
    assert any(token.kind == 160 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
