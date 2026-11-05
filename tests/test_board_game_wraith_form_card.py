"""Wraith Form caps HP loss for its printed number of rounds."""

import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, WRAITH_FORM
from spire_rl.game.content.board_game.powers import INVINCIBLE_PLAYER


@pytest.mark.parametrize("card,rounds", ((WRAITH_FORM, 2),
                                         (WRAITH_FORM.upgrade, 3)))
def test_wraith_form_and_upgrade_cap_each_round_then_exhaust(card, rounds):
    state = new_game(deck=(), cards=CARDS, player_hp=20, enemy_hp=20,
                     enemy_attack=5)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert played.energy == 0
    assert played.power_stacks[INVINCIBLE_PLAYER.key] == 1
    assert played.player_hp_loss_cap_remaining == 1
    assert played.active_powers == [card.key]
    current = played
    for turn in range(1, rounds + 1):
        current = step(current, EndTurn())
        assert current.player_hp == 20 - turn
        if turn < rounds:
            assert current.player_hp_loss_cap_remaining == 1
            assert current.timed_power_instances[0][1] == rounds - turn
        else:
            assert current.player_hp_loss_cap_remaining is None
            assert current.timed_power_instances == []
    assert current.exhaust_pile == [card.key]
    assert current.active_powers == []
    assert current.powers_played_this_combat == 0
    unprotected = step(current, EndTurn())
    assert unprotected.player_hp == 20 - rounds - 5


def test_wraith_form_uses_block_before_the_one_hp_cap():
    state = new_game(deck=(), cards=CARDS, player_hp=20, enemy_hp=20,
                     enemy_attack=5)
    state.hand = [WRAITH_FORM.key]
    played = step(state, PlayCard(0))
    played.block = 3
    next_turn = step(played, EndTurn())
    assert next_turn.player_hp == 19
    assert next_turn.block == 0


def test_wraith_form_encoder_carries_duration_cap_and_expiry():
    assert CARDS[WRAITH_FORM.key] is WRAITH_FORM
    assert CARDS[WRAITH_FORM.upgrade.key] is WRAITH_FORM.upgrade
    for card, rounds in ((WRAITH_FORM, 2), (WRAITH_FORM.upgrade, 3)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_TIMED_POWER
                   and token.resource == Resource.TURN_NUMBER
                   and token.amount == pytest.approx(math.log1p(rounds))
                   for token in tokens)
        assert any(token.effect_type == EffectType.SET_HP_LOSS_CAP
                   for token in tokens)
        assert any(token.kind == 105 for token in tokens)
        assert any(token.kind == 96 and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)


def test_wraith_form_caps_total_hp_loss_across_multiple_events_in_round():
    self_loss = CardDefinition("wraith_test_self_loss", 0, (
        Effect(EffectType.LOSE_HP, 3, Target.SELF),))
    cards = {**CARDS, self_loss.key: self_loss}
    state = new_game(deck=(), cards=cards, player_hp=10,
                     enemy_hp=20, enemy_attack=5)
    state.hand = [WRAITH_FORM.key, self_loss.key, self_loss.key]
    powered = step(state, PlayCard(0))
    first_loss = step(powered, PlayCard(0))
    second_loss = step(first_loss, PlayCard(0))
    assert (first_loss.player_hp, second_loss.player_hp) == (9, 9)
    assert second_loss.player_hp_loss_cap_remaining == 0

    next_round = step(second_loss, EndTurn())
    assert next_round.player_hp == 9
    assert next_round.player_hp_loss_cap_remaining == 1
