import pytest

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, EnemyDefinition, EnemyMove, Target


def _enemy() -> EnemyDefinition:
    return EnemyDefinition("roller", hp=8, attack=0, moves=(
        EnemyMove("buff", (1, 2), (
            Effect(EffectType.GAIN_STRENGTH, 1, Target.ENEMY),
            Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),
        )),
        EnemyMove("guard", (3, 4), (
            Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),
            Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),
        )),
        EnemyMove("attack", (5, 6), (Effect(EffectType.DEAL_DAMAGE, 3, Target.PLAYER),)),
    ))


def test_die_controlled_enemy_buff_block_and_attack():
    attack = CardDefinition("attack", 0, (Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),))
    state = new_game(deck=(attack.key,) * 3, cards={attack.key: attack},
                     hand_size=1, enemy=_enemy())
    assert state.enemy_roll in range(1, 7)
    state.enemy_move_index = 0
    state.enemy_weak = 1
    after_buff = step(state, EndTurn())
    assert (after_buff.enemy_block, after_buff.enemy_strength, after_buff.enemy_weak) == (2, 1, 1)
    after_attack = step(after_buff, PlayCard(0))
    assert (after_attack.enemy_hp, after_attack.enemy_block) == (8, 0)
    after_attack.enemy_move_index = 2
    next_turn = step(after_attack, EndTurn())
    assert (next_turn.player_hp, next_turn.enemy_weak) == (27, 0)


def test_enemy_die_rolls_cover_six_faces_and_encode_moves():
    with pytest.raises(ValueError):
        EnemyDefinition("invalid", 3, 0, (EnemyMove("one", (1,), ()),))
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(_enemy()).shape == (16,)


def test_enemy_roll_assignment_changes_semantic_tokens():
    enemy = _enemy()
    moved = EnemyDefinition("other", 8, 0, (
        EnemyMove("buff", (5, 6), enemy.moves[0].effects),
        EnemyMove("guard", (3, 4), enemy.moves[1].effects),
        EnemyMove("attack", (1, 2), enemy.moves[2].effects),
    ))
    assert mechanic_tokens(enemy) != mechanic_tokens(moved)
