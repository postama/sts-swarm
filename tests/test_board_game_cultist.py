import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, Resource, new_game, step
from spire_rl.game.content.board_game.enemies import CULTIST, ENEMIES
from spire_rl.game.definitions import EffectType, Trigger


def test_cultist_ritual_and_first_three_attacks():
    assert ENEMIES[CULTIST.key] is CULTIST
    state = new_game(enemy=CULTIST)
    assert (state.enemy_hp, state.enemy_attack, state.enemy_ritual) == (9, 1, 1)
    assert state.enemy_power_stacks == {"Ritual": 1}
    for expected_hp, expected_strength, expected_attack in ((29, 1, 2),
                                                           (27, 2, 3),
                                                           (24, 3, 4)):
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_strength, state.enemy_attack) == (
            expected_hp, expected_strength, expected_attack)


def test_cultist_source_mechanics_are_model_inputs():
    tokens = mechanic_tokens(CULTIST)
    assert any(token.trigger == Trigger.PRE_BATTLE for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RITUAL
               and token.trigger == Trigger.ENEMY_TURN_END_AFTER_FIRST
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(1) for token in tokens)
    assert [token.kind for token in tokens].count(22) == 2
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(CULTIST).shape == (16,)


def test_cultist_opening_attack_hits_block_before_hp_and_still_gains_strength():
    state = new_game(enemy=CULTIST)
    state.block = 1
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (state.player_hp, 0)
    assert (after.enemy_strength, after.enemy_ritual) == (1, 1)
