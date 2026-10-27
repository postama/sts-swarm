from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import PlayCard, new_game, step
from spire_rl.game.definitions import (CardDefinition, Effect, EffectType,
                                      Resource, Target)


def test_damage_equal_block_uses_current_block_and_attack_modifiers():
    card = CardDefinition("slam", 0, (Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),))
    state = new_game(deck=(card.key,), cards={card.key: card}, hand_size=1)
    state.block = 2
    state.player_strength = 1
    state.enemy_vulnerable = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.enemy_vulnerable, result.block) == (24, 0, 2)


def test_damage_equal_block_identifies_block_as_model_input():
    card = CardDefinition("block_damage", 0, (
        Effect(EffectType.DEAL_DAMAGE_EQUAL_BLOCK, 0, Target.ENEMY),
    ))
    assert any(token.kind == 5
               and token.effect_type == EffectType.DEAL_DAMAGE_EQUAL_BLOCK
               and token.resource == Resource.PLAYER_BLOCK
               for token in mechanic_tokens(card))
