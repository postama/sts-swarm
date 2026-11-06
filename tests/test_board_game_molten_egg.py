"""Molten Egg upgrades three obtained Attacks, except free later elite upgrades."""

from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Resource, RoomKind, RunRegion, Trigger,
                           enter_room, new_run, obtain_card, pay_relic)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.relics import MOLTEN_EGG, RELICS


def test_molten_egg_upgrades_attacks_for_three_uses_only():
    state = new_run((), CARDS, player_hp=10, relics=(MOLTEN_EGG,))
    skill = obtain_card(state, DEFEND_RED)
    assert (skill.deck[-1], skill.relic_charges) == (DEFEND_RED.key, (3,))
    for charge in (2, 1):
        skill = obtain_card(skill, STRIKE_RED)
        assert (skill.deck[-1], skill.relic_charges) == (
            STRIKE_RED.upgrade.key, (charge,))
    assert pay_relic(skill, 0).relics == ()
    depleted = obtain_card(skill, STRIKE_RED)
    assert (depleted.deck[-1], depleted.relic_charges, depleted.relics) == (
        STRIKE_RED.upgrade.key, (), ())
    spent = obtain_card(depleted, STRIKE_RED)
    assert spent.deck[-1] == STRIKE_RED.key
    with pytest.raises(IndexError):
        pay_relic(spent, 0)


def test_molten_egg_later_elite_upgrade_is_free():
    state = new_run((), CARDS, player_hp=10, relics=(MOLTEN_EGG,),
                    region=RunRegion.CITY)
    elite = enter_room(state, RoomKind.ELITE)
    result = obtain_card(elite, STRIKE_RED)
    assert (result.deck[-1], result.relic_charges) == (
        STRIKE_RED.upgrade.key, (3,))


def test_molten_egg_does_not_spend_charge_on_already_upgraded_attack():
    state = new_run((), CARDS, player_hp=10, relics=(MOLTEN_EGG,))
    result = obtain_card(state, STRIKE_RED.upgraded())
    assert result.deck[-1] == STRIKE_RED.upgrade.key
    assert result.relic_charges == (3,)


def test_molten_egg_model_input_has_kind_charges_and_exception():
    assert RELICS[MOLTEN_EGG.key] is MOLTEN_EGG
    tokens = mechanic_tokens(MOLTEN_EGG)
    assert any(token.kind == 154 and token.resource == Resource.RELIC_CHARGES
               and token.amount == log1p(3)
               for token in tokens)
    assert any(token.kind == 155 and token.card_kind == CardKind.ATTACK
               and token.trigger == Trigger.CARD_OBTAIN_ATTEMPT for token in tokens)
    assert any(token.kind == 156 and token.room_kind == RoomKind.ELITE
               and token.resource == Resource.RUN_REGION for token in tokens)
    assert any(token.kind == 158 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
