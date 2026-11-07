import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseScryDiscards, Effect,
                           EffectType, EndTurn, PlayCard, Resource, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.powers import FORESIGHT, POWERS
from spire_rl.game.content.board_game.relics import NECRONOMICON


_GRANT = CardDefinition("foresight_power_grant_test", 0, (
    Effect(EffectType.APPLY_POWER, 2, Target.SELF, power=FORESIGHT),
), power=True)
_FILLERS = tuple(CardDefinition(f"foresight_power_filler_{i}", 0, ())
                 for i in range(3))
_CARDS = {card.key: card for card in (_GRANT, *_FILLERS)}


def test_foresight_scries_per_stack_before_turn_draw():
    state = new_game(deck=(), cards=_CARDS, hand_size=1, enemy_attack=0)
    state.hand = [_GRANT.key]
    state.draw_pile = [card.key for card in _FILLERS]
    powered = step(state, PlayCard(0))
    pending = step(powered, EndTurn())
    assert POWERS[FORESIGHT.key] is FORESIGHT
    assert pending.pending_scry_cards == (_FILLERS[2].key, _FILLERS[1].key)
    assert pending.hand == []
    resolved = step(pending, ChooseScryDiscards((0,)))
    assert resolved.hand == [_FILLERS[1].key]


def test_foresight_encoder_exposes_turn_start_scry_scaling():
    tokens = mechanic_tokens(FORESIGHT)
    assert any(token.trigger == Trigger.TURN_START for token in tokens)
    assert any(token.effect_type == EffectType.SCRY
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(1))
               for token in tokens)
    assert any(token.kind == 25 for token in tokens)


def test_foresight_scry_resolves_before_next_die_roll():
    state = new_game(seed=3, deck=(), cards=_CARDS, hand_size=1,
                     enemy_attack=0, relics=(NECRONOMICON,))
    state.hand = [_GRANT.key]
    state.draw_pile = [card.key for card in _FILLERS]
    powered = step(state, PlayCard(0))
    pending = step(powered, EndTurn())
    assert pending.pending_scry_cards
    assert pending.pending_turn_start_after_scry
    assert pending.rng.state == powered.rng.state
    assert pending.enemy_roll == powered.enemy_roll
    resolved = step(pending, ChooseScryDiscards())
    assert resolved.rng.state != powered.rng.state
    assert resolved.turn == powered.turn + 1
