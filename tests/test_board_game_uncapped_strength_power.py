from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Target,
                           new_game, step)
from spire_rl.game.content.board_game.powers import POWERS, UNCAPPED_STRENGTH


def test_uncapped_strength_power_stacks_beyond_normal_cap():
    assert POWERS[UNCAPPED_STRENGTH.key] is UNCAPPED_STRENGTH
    grant = CardDefinition("grant_uncapped_strength_fixture", 0, (
        Effect(EffectType.APPLY_POWER, 2, Target.ENEMY,
               power=UNCAPPED_STRENGTH),
    ))
    state = new_game(deck=(), cards={grant.key: grant})
    state.hand = [grant.key]
    state.enemy_strength = 8
    result = step(state, PlayCard(0))
    assert result.enemy_strength == 10
    assert result.enemy_power_stacks[UNCAPPED_STRENGTH.key] == 2
    assert any(token.kind == 123 for token in mechanic_tokens(UNCAPPED_STRENGTH))
    assert SemanticEntityEncoder()(UNCAPPED_STRENGTH).shape == (64,)
