import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, OrbDefinition, PlayCard,
                           Resource, Target, new_game, step)


BLOCK = CardDefinition("orb-count-block", 1, (
    Effect(EffectType.GAIN_BLOCK, 1, Target.SELF, bonus_per_orb=2),
))
ORB = OrbDefinition("counted-orb", (), ())


@pytest.mark.parametrize("count,expected", [(0, 3), (1, 5), (3, 9)])
def test_block_scales_with_orbs_and_applies_dexterity_once(count, expected):
    state = new_game(deck=(BLOCK.key,), cards={BLOCK.key: BLOCK}, hand_size=1,
                     orb_slots=3)
    state.hand = [BLOCK.key]
    state.orbs = [ORB] * count
    state.player_dexterity = 2
    result = step(state, PlayCard(0))
    assert result.block == expected


def test_block_orb_scaling_is_typed_model_input():
    token = next(t for t in mechanic_tokens(BLOCK) if t.effect_type)
    assert token.effect_type == EffectType.GAIN_BLOCK
    assert token.resource == Resource.ORBS_IN_PLAY
    assert token.bonus_per_orb > 0
    assert SemanticEntityEncoder(embedding_dim=16, heads=2, layers=1)(BLOCK).shape == (16,)
    with pytest.raises(ValueError, match="orb-count bonus"):
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY, bonus_per_orb=1)


def test_orb_scaled_block_can_target_any_player_in_solo_combat():
    card = CardDefinition("any-player-orb-block", 1, (
        Effect(EffectType.GAIN_BLOCK, 1, Target.ANY_PLAYER, bonus_per_orb=2),
    ))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1,
                     orb_slots=2)
    state.orbs = [ORB, ORB]
    result = step(state, PlayCard(0))
    assert result.block == 5
    token = next(t for t in mechanic_tokens(card) if t.kind == 5)
    assert (token.target, token.resource) == (Target.ANY_PLAYER,
                                              Resource.ORBS_IN_PLAY)
