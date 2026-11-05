from spire_rl.game import (CardDefinition, Effect, EffectType, EnemyDefinition,
                           PlayCard, Target, new_game, step)
from spire_rl.game.definitions import ScriptedEnemyMove


def test_block_per_attacking_enemy_counts_enemies_not_hits_and_scales_dexterity():
    attack = Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER)
    defend = Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY)
    enemies = (
        EnemyDefinition("one-hit", 8, 0, scripted_moves=(
            ScriptedEnemyMove("attack", (attack,)),)),
        EnemyDefinition("two-hits", 8, 0, scripted_moves=(
            ScriptedEnemyMove("attack-twice", (attack, attack)),)),
        EnemyDefinition("defend", 8, 0, scripted_moves=(
            ScriptedEnemyMove("defend", (defend,)),)),
    )
    card = CardDefinition("block-each-attacker", 0, (
        Effect(EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY, 2, Target.SELF),))
    state = new_game(deck=(), cards={card.key: card}, enemies=enemies)
    state.hand = [card.key]
    state.player_dexterity = 1
    result = step(state, PlayCard(0))
    assert result.block == 6
