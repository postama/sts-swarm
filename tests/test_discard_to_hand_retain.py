import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Resource, Target, Trigger, legal_actions, new_game, step)


MOVE = Effect(EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN, 2, Target.SELF)
SOURCE = CardDefinition("move_and_retain", 1, (MOVE,))
FILLERS = tuple(CardDefinition(f"filler_{i}", 0, ()) for i in range(4))
CARDS = {card.key: card for card in (SOURCE, *FILLERS)}


def test_selected_discard_cards_enter_hand_and_only_they_are_retained():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [SOURCE.key, FILLERS[3].key]
    state.discard_pile = [card.key for card in FILLERS[:3]]
    choice = PlayCard(0, discard_indices=(0, 2))
    assert choice in legal_actions(state)
    assert PlayCard(0, discard_indices=(0,)) not in legal_actions(state)
    played = step(state, choice)
    assert played.hand == [FILLERS[3].key, FILLERS[0].key, FILLERS[2].key]
    assert played.forced_retain_hand_indices == {1, 2}
    assert played.discard_pile == [FILLERS[1].key, SOURCE.key]
    next_turn = step(played, EndTurn())
    assert next_turn.hand[:2] == [FILLERS[0].key, FILLERS[2].key]
    assert next_turn.retained_hand_indices == {0, 1}
    assert next_turn.forced_retain_hand_indices == set()
    assert FILLERS[3].key not in next_turn.hand[:2]


def test_transfer_selects_every_available_card_if_fewer_than_amount():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [SOURCE.key]
    state.discard_pile = [FILLERS[0].key]
    assert PlayCard(0, discard_indices=(0,)) in legal_actions(state)
    assert PlayCard(0) not in legal_actions(state)


def test_transfer_encoder_exposes_count_zones_and_retain_timing():
    tokens = mechanic_tokens(SOURCE)
    assert any(token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN
               for token in tokens)
    assert any(token.kind == 94 and token.resource == Resource.DISCARD_PILE_CARDS
               and token.amount == pytest.approx(math.log1p(2)) for token in tokens)
    assert any(token.kind == 95 and token.resource == Resource.HAND_CARDS for token in tokens)
    assert any(token.kind == 8 and token.trigger == Trigger.END_TURN for token in tokens)
