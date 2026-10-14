"""Toxic Egg upgrades three obtained Skills, except free later elite upgrades."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Resource, RoomKind, RunRegion, Trigger,
                           enter_room, new_run, obtain_card, pay_relic)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED, STRIKE_RED
from spire_rl.game.content.board_game.relics import RELICS, TOXIC_EGG


def test_toxic_egg_upgrades_skills_for_three_uses_only():
    state = new_run((), CARDS, player_hp=10, relics=(TOXIC_EGG,))
    attack = obtain_card(state, STRIKE_RED)
    assert (attack.deck[-1], attack.relic_charges) == (STRIKE_RED.key, (3,))
    for charge in (2, 1, 0):
        attack = obtain_card(attack, DEFEND_RED)
        assert (attack.deck[-1], attack.relic_charges) == (
            DEFEND_RED.upgrade.key, (charge,))
    spent = obtain_card(attack, DEFEND_RED)
    assert (spent.deck[-1], spent.relic_charges) == (DEFEND_RED.key, (0,))
    with pytest.raises(ValueError, match="spent"):
        pay_relic(spent, 0)


def test_toxic_egg_later_elite_upgrade_is_free():
    state = new_run((), CARDS, player_hp=10, relics=(TOXIC_EGG,),
                    region=RunRegion.BEYOND)
    elite = enter_room(state, RoomKind.ELITE)
    result = obtain_card(elite, DEFEND_RED)
    assert (result.deck[-1], result.relic_charges) == (
        DEFEND_RED.upgrade.key, (3,))


def test_toxic_egg_model_input_has_kind_charges_and_exception():
    assert RELICS[TOXIC_EGG.key] is TOXIC_EGG
    tokens = mechanic_tokens(TOXIC_EGG)
    assert any(token.kind == 154 and token.resource == Resource.RELIC_CHARGES
               for token in tokens)
    assert any(token.kind == 155 and token.card_kind == CardKind.SKILL
               and token.trigger == Trigger.CARD_OBTAIN_ATTEMPT for token in tokens)
    assert any(token.kind == 156 and token.room_kind == RoomKind.ELITE
               and token.resource == Resource.RUN_REGION for token in tokens)
