import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EndTurn, PlayCard, Resource, Stance,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, DEFEND_WATCHER,
                                                    MEDITATE, STRIKE_WATCHER)
from spire_rl.game.content.board_game.powers import CONCLUSION


@pytest.mark.parametrize(("card", "indices"), (
    (MEDITATE, (0,)), (MEDITATE.upgraded(), (0, 1)),
))
def test_meditate_recovers_selected_cards_and_retain_them(card, indices):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, DEFEND_WATCHER.key]
    state.discard_pile = [STRIKE_WATCHER.key, DEFEND_WATCHER.key]
    choice = PlayCard(0, discard_indices=indices)
    assert choice in legal_actions(state)
    played = step(state, choice)
    selected = [STRIKE_WATCHER.key, DEFEND_WATCHER.key][:len(indices)]
    assert played.hand == [DEFEND_WATCHER.key] + selected
    assert played.forced_retain_hand_indices == set(range(1, 1 + len(indices)))
    assert (played.energy, played.stance) == (2, Stance.CALM)
    assert played.power_stacks[CONCLUSION.key] == 1
    assert not any(isinstance(action, PlayCard) for action in legal_actions(played))
    next_turn = step(played, EndTurn())
    assert next_turn.hand[:len(indices)] == selected
    assert next_turn.retained_hand_indices == set(range(len(indices)))
    assert CONCLUSION.key not in next_turn.power_stacks


def test_meditate_encoder_shows_recovery_count_calm_and_play_restriction():
    for card, count in ((MEDITATE, 1), (MEDITATE.upgraded(), 2)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.MOVE_CHOSEN_DISCARD_TO_HAND_RETAIN
                   and token.amount == pytest.approx(math.log1p(count))
                   for token in tokens)
        assert any(token.kind == 94 and token.resource == Resource.DISCARD_PILE_CARDS
                   for token in tokens)
        assert any(token.effect_type == EffectType.CHANGE_STANCE
                   and token.stance == Stance.CALM for token in tokens)
        assert any(token.kind == 89 for token in tokens)
