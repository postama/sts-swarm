from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_remove_enemy_block_precedes_card_damage():
    breaker = CardDefinition("breaker", 0, (
        Effect(EffectType.REMOVE_BLOCK, 0, Target.ENEMY),
        Effect(EffectType.DEAL_DAMAGE, 2, Target.ENEMY),
    ))
    state = new_game(deck=(breaker.key,), cards={breaker.key: breaker}, hand_size=1)
    state.enemy_block = 3
    result = step(state, PlayCard(0))
    assert (result.enemy_block, result.enemy_hp) == (0, state.enemy_hp - 2)
    assert (state.enemy_block, state.enemy_hp) == (3, result.enemy_hp + 2)
