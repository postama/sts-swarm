from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target


def test_damage_equal_block_uses_current_block_and_attack_modifiers():
    card = CardDefinition("slam", 0, (Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.block = 2
    state.player_strength = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.block) == (24, 0, 2)
