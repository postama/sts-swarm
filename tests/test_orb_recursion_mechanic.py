import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, legal_actions, new_game, step)
from spire_rl.game.content.board_game.orbs import FROST, LIGHTNING


RECURSE = CardDefinition("test_recurse", 1, (
    Effect(EffectType.RECURSE_ORB, 1, Target.CHOSEN_ORB),))


def test_recursion_evokes_selected_orb_and_moves_it_to_end():
    state = new_game(deck=(RECURSE.key,), cards={RECURSE.key: RECURSE}, hand_size=1,
                     enemy_attack=0)
    state.orbs = [LIGHTNING, FROST]
    assert legal_actions(state) == (PlayCard(0, 0), PlayCard(0, 1), EndTurn())
    light = step(state, PlayCard(0, 0))
    assert (light.enemy_hp, light.orbs) == (state.enemy_hp - 2, [FROST, LIGHTNING])
    frost = step(state, PlayCard(0, 1))
    assert (frost.block, frost.orbs) == (1, [LIGHTNING, FROST])
    assert state.orbs == [LIGHTNING, FROST]


def test_recursion_encoding_and_invalid_amount():
    token = mechanic_tokens(RECURSE)[-1]
    assert (token.effect_type, token.target) == (EffectType.RECURSE_ORB, Target.CHOSEN_ORB)
    with pytest.raises(ValueError):
        Effect(EffectType.RECURSE_ORB, 2, Target.CHOSEN_ORB)
