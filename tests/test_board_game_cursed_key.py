"""Cursed Key draws two physical Curses and grants Energy each combat turn."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, EffectType, EndTurn, EnemyDefinition,
                           Resource, Trigger, begin_combat, equip_relic,
                           new_run, pay_relic, step)
from spire_rl.game.content.board_game.cards import (CARDS, CLUMSY, INJURY,
                                                      STRIKE_RED)
from spire_rl.game.content.board_game.relics import CURSED_KEY, OMAMORI, RELICS


def test_cursed_key_adds_two_curses_and_one_energy_each_turn() -> None:
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=10,
                  curse_deck=(INJURY.key, CLUMSY.key))
    equipped = equip_relic(run, CURSED_KEY)
    assert equipped.deck == (STRIKE_RED.key, INJURY.key, CLUMSY.key)
    assert equipped.curse_deck == ()
    assert run.deck == (STRIKE_RED.key,)
    with pytest.raises(ValueError, match="cannot be used as payment"):
        pay_relic(equipped, 0)
    combat = begin_combat(equipped, EnemyDefinition("dummy", 5, 0))
    assert combat.energy == 4
    assert combat.extra_energy_per_turn == 1
    second = step(combat, EndTurn())
    assert second.energy == 4


def test_omamori_prevents_curses_but_not_cursed_key_energy() -> None:
    run = new_run((), {}, player_hp=10, relics=(OMAMORI,),
                  curse_deck=(INJURY.key, CLUMSY.key))
    equipped = equip_relic(run, CURSED_KEY)
    assert equipped.deck == ()
    assert equipped.curse_deck == ()
    assert begin_combat(equipped, EnemyDefinition("dummy", 5, 0)).energy == 4


def test_cursed_key_model_input_carries_curse_and_energy_resources() -> None:
    assert RELICS[CURSED_KEY.key] is CURSED_KEY
    tokens = mechanic_tokens(CURSED_KEY)
    assert any(token.trigger == Trigger.EQUIP for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_CURSES
               and token.resource == Resource.MASTER_DECK_CARDS
               and token.card_kind == CardKind.CURSE
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY_PER_TURN
               and token.resource == Resource.ENERGY
               and token.amount == math.log1p(1) for token in tokens)
