import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, EffectType, PlayCard, Resource,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FORCE_FIELD


@pytest.mark.parametrize("upgraded,block", ((False, 3), (True, 4)))
def test_force_field_cost_tracks_powers_in_play_and_gains_block(upgraded, block):
    card = FORCE_FIELD.upgraded() if upgraded else FORCE_FIELD
    power = CardDefinition("force-field-power", 0, (), power=True)
    state = new_game(deck=(), cards={**CARDS, power.key: power}, enemy_attack=0)
    state.hand = [power.key, power.key, card.key]
    state.energy = 1
    assert PlayCard(2) not in legal_actions(state)
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.active_powers == [power.key, power.key]
    assert PlayCard(0) in legal_actions(powered)
    played = step(powered, PlayCard(0))
    assert (played.energy, played.block) == (0, block)
    assert card.cost == 3


def test_force_field_loses_discount_when_powers_leave_play():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [FORCE_FIELD.key]
    state.energy = 1
    state.active_powers = ["expired-a", "expired-b"]
    state.powers_played_this_combat = 2
    assert PlayCard(0) in legal_actions(state)
    state.active_powers.clear()
    assert PlayCard(0) not in legal_actions(state)


def test_force_field_encoder_keeps_block_and_cost_discount_distinct():
    tokens = mechanic_tokens(FORCE_FIELD)
    assert any(token.effect_type == EffectType.GAIN_BLOCK and
               token.amount == math.log1p(3) for token in tokens)
    assert any(token.kind == 55 and
               token.resource == Resource.PLAYER_POWERS_IN_PLAY and
               token.amount == math.log1p(1) for token in tokens)
