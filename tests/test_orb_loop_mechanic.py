import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, IllegalAction,
                           PlayCard, Target, Trigger, legal_actions, new_game, step)
from spire_rl.game.content.board_game.orbs import DARK, FROST, LIGHTNING


def _loop_state(amount=1):
    card = CardDefinition("loop", 0, (Effect(EffectType.GAIN_ORB_LOOP, amount, Target.SELF),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     enemy_attack=2)
    state.orbs = [LIGHTNING, FROST]
    return step(state, PlayCard(0))


def test_loop_choices_resolve_before_normal_passives_and_enemy_attack():
    state = _loop_state()
    assert state.orb_loops == [1]
    assert legal_actions(state) == (EndTurn((0,)), EndTurn((1,)))
    lightning = step(state, EndTurn((0,)))
    assert lightning.enemy_hp == state.enemy_hp - 2
    assert lightning.player_hp == state.player_hp - 1
    frost = step(state, EndTurn((1,)))
    assert frost.enemy_hp == state.enemy_hp - 1
    assert frost.player_hp == state.player_hp
    with pytest.raises(IllegalAction):
        step(state, EndTurn())


def test_each_loop_instance_has_its_own_choice_and_dark_is_excluded():
    state = _loop_state()
    state.orb_loops = [1, 2]
    assert len(legal_actions(state)) == 4
    selected = step(state, EndTurn((0, 1)))
    assert selected.enemy_hp == state.enemy_hp - 2
    assert selected.player_hp == state.player_hp
    state.orbs = [DARK, FROST]
    assert legal_actions(state) == (EndTurn((1, 1)),)
    state.orbs = [DARK]
    assert legal_actions(state) == (EndTurn(),)


def test_loop_timing_and_dark_exclusion_are_encoded():
    card = CardDefinition("loop", 0, (Effect(EffectType.GAIN_ORB_LOOP, 2, Target.SELF),))
    assert any(token.trigger == Trigger.END_TURN for token in mechanic_tokens(card))
    assert any(token.kind == 21 for token in mechanic_tokens(DARK))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)([card, DARK]).shape == (2, 16)
