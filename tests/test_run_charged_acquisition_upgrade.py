"""Charged acquisition upgrades share one run rule and explicit model inputs."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardKind, RelicDefinition, Resource, RoomKind,
                           RunRegion, Trigger, enter_room, equip_relic,
                           new_run, obtain_card, pay_relic)
from spire_rl.game.content.board_game.cards import CARDS, DEFEND_RED, STRIKE_RED


EGG = RelicDefinition("test-egg", (), initial_charges=3,
                      upgrade_obtained_kinds=(CardKind.ATTACK,),
                      free_upgrade_in_late_elite=True,
                      usable_as_payment=True, payment_requires_charge=True)


def test_matching_unupgraded_acquisitions_use_charges():
    state = new_run((), CARDS, player_hp=10, relics=(EGG,))
    skill = obtain_card(state, DEFEND_RED)
    assert (skill.deck, skill.relic_charges) == ((DEFEND_RED.key,), (3,))
    upgraded = obtain_card(skill, STRIKE_RED.upgrade)
    assert upgraded.deck[-1] == STRIKE_RED.upgrade.key
    assert upgraded.relic_charges == (3,)
    for remaining in (2, 1, 0):
        upgraded = obtain_card(upgraded, STRIKE_RED)
        assert upgraded.deck[-1] == STRIKE_RED.upgrade.key
        assert upgraded.relic_charges == (remaining,)
    spent = obtain_card(upgraded, STRIKE_RED)
    assert spent.deck[-1] == STRIKE_RED.key
    assert spent.relic_charges == (0,)
    with pytest.raises(ValueError, match="spent"):
        pay_relic(spent, 0)
    assert state.relic_charges == (3,)


def test_later_act_elite_upgrades_do_not_spend_charges():
    state = new_run((), CARDS, player_hp=10, relics=(EGG,),
                    region=RunRegion.CITY)
    elite = enter_room(state, RoomKind.ELITE)
    free = obtain_card(elite, STRIKE_RED)
    assert (free.deck, free.relic_charges) == ((STRIKE_RED.upgrade.key,), (3,))
    ordinary = obtain_card(enter_room(free, RoomKind.COMBAT), STRIKE_RED)
    assert ordinary.relic_charges == (2,)
    first_act_elite = enter_room(new_run((), CARDS, player_hp=10,
                                         relics=(EGG,)), RoomKind.ELITE)
    assert obtain_card(first_act_elite, STRIKE_RED).relic_charges == (2,)


def test_charge_state_stays_aligned_through_equip_and_payment():
    state = new_run((), CARDS, player_hp=10)
    equipped = equip_relic(state, EGG)
    assert equipped.relic_charges == (3,)
    paid = pay_relic(equipped, 0)
    assert (paid.relics, paid.relic_charges) == ((), ())
    restored = new_run((), CARDS, player_hp=10, relics=(EGG,),
                       relic_charges=(1,))
    assert restored.relic_charges == (1,)
    with pytest.raises(ValueError, match="charges"):
        new_run((), CARDS, player_hp=10, relics=(EGG,), relic_charges=(4,))
    with pytest.raises(ValueError, match="charges"):
        new_run((), CARDS, player_hp=10, relics=(EGG,), relic_charges=(1.5,))


def test_upgrade_kind_charge_and_elite_condition_are_encoded():
    tokens = mechanic_tokens(EGG)
    assert any(token.kind == 154 and token.resource == Resource.RELIC_CHARGES
               and token.amount > 0 for token in tokens)
    assert any(token.kind == 155 and token.trigger == Trigger.CARD_OBTAIN_ATTEMPT
               and token.card_kind == CardKind.ATTACK for token in tokens)
    assert any(token.kind == 156 and token.room_kind == RoomKind.ELITE
               and token.resource == Resource.RUN_REGION for token in tokens)
    assert any(token.kind == 157 and token.resource == Resource.RELIC_CHARGES
               for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(EGG).shape == (16,)


def test_consumed_relic_leaves_inventory_on_last_charge():
    one_use = RelicDefinition("one-use-egg", (), initial_charges=1,
                              upgrade_obtained_kinds=(CardKind.ATTACK,),
                              consumed_when_charges_deplete=True)
    state = new_run((), CARDS, player_hp=10, relics=(one_use,))
    result = obtain_card(state, STRIKE_RED)
    assert result.deck == (STRIKE_RED.upgrade.key,)
    assert (result.relics, result.relic_charges) == ((), ())
    assert state.relic_charges == (1,)
    with pytest.raises(ValueError, match="charges"):
        new_run((), CARDS, player_hp=10, relics=(one_use,), relic_charges=(0,))
    tokens = mechanic_tokens(one_use)
    assert any(token.kind == 158 and token.resource == Resource.OWNED_RELICS
               for token in tokens)
