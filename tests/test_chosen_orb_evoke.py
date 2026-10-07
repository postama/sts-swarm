import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, IllegalAction,
                           PlayCard, Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


EVOKE_TWICE = CardDefinition("test_evoke", 1, (
    Effect(EffectType.EVOKE_ORB, 2, Target.CHOSEN_ORB),))


def _state():
    return new_game(deck=(EVOKE_TWICE.key,), cards={EVOKE_TWICE.key: EVOKE_TWICE},
                    hand_size=1, enemy_attack=0)


def test_distinct_orbs_offer_slot_choice_and_evoke_selected_twice():
    state = _state()
    state.orbs = [LIGHTNING, FROST]
    assert legal_actions(state) == (PlayCard(0, 0), PlayCard(0, 1), EndTurn())
    frost = step(state, PlayCard(0, 1))
    assert (frost.block, frost.enemy_hp, frost.orbs) == (2, 30, [LIGHTNING])
    lightning = step(state, PlayCard(0, 0))
    assert (lightning.block, lightning.enemy_hp, lightning.orbs) == (0, 26, [FROST])
    assert state.orbs == [LIGHTNING, FROST]
    with pytest.raises(IllegalAction):
        step(state, PlayCard(0))
    with pytest.raises(IllegalAction):
        step(state, PlayCard(0, 2))


def test_identical_orbs_auto_choose_first_and_empty_slot_is_no_op():
    state = _state()
    state.orbs = [LIGHTNING, LIGHTNING]
    assert legal_actions(state) == (PlayCard(0, 0), EndTurn())
    result = step(state, PlayCard(0, 0))
    assert result.orbs == [LIGHTNING]
    assert result.enemy_hp == 26
    empty = _state()
    assert legal_actions(empty) == (PlayCard(0), EndTurn())
    spent = step(empty, PlayCard(0))
    assert spent.energy == 2
    assert spent.orbs == []


def test_chosen_orb_evoke_is_explicit_in_mechanics():
    token = mechanic_tokens(EVOKE_TWICE)[-1]
    assert (token.effect_type, token.target, token.amount) == (
        EffectType.EVOKE_ORB, Target.CHOSEN_ORB, pytest.approx(math.log1p(2)))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(EVOKE_TWICE).shape == (16,)
    with pytest.raises(ValueError):
        Effect(EffectType.EVOKE_ORB, 2, Target.SELF)
