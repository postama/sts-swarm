import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Resource,
                           Target, new_game, step)


ATTACK = CardDefinition("first-turn-attack", 0, (
    Effect(EffectType.DEAL_DAMAGE, 2, Target.ALL_ENEMIES, bonus_on_first_turn=1),
))


@pytest.mark.parametrize("turn,damage", [(1, 3), (2, 2), (4, 2)])
def test_first_turn_bonus_only_applies_on_first_combat_turn(turn, damage):
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK}, hand_size=1)
    state.hand = [ATTACK.key]
    state.turn = turn
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - damage


def test_first_turn_bonus_applies_before_strength_and_vulnerable():
    state = new_game(deck=(ATTACK.key,), cards={ATTACK.key: ATTACK}, hand_size=1)
    state.hand = [ATTACK.key]
    state.player_strength = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert result.enemy_hp == state.enemy_hp - 8


def test_first_turn_bonus_is_typed_model_input():
    token = next(t for t in mechanic_tokens(ATTACK) if t.effect_type)
    assert token.resource == Resource.TURN_NUMBER
    assert token.bonus_on_first_turn > 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(ATTACK).shape == (16,)
    with pytest.raises(ValueError, match="first-turn bonus"):
        Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_on_first_turn=1)
