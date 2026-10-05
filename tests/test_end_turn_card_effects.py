from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.definitions import CardDefinition, Effect, EffectType, Target
from spire_rl.encoding.entity_encoder import mechanic_tokens


def test_unplayed_card_deals_turn_end_damage_through_block():
    burn = CardDefinition("burn", 0, (), playable=False,
                          end_turn_effects=(Effect(EffectType.DEAL_DAMAGE, 2, Target.PLAYER),))
    state = new_game(deck=(burn.key,), cards={burn.key: burn},
                     enemy_attack=0, hand_size=1)
    state.block = 1
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert result.hand == [burn.key]
    assert any(token.trigger == 5 for token in mechanic_tokens(burn))


def test_enemy_attack_uses_remaining_block_after_turn_end_damage():
    burn = CardDefinition("burn", 0, (), playable=False,
                          end_turn_effects=(Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),))
    state = new_game(deck=(burn.key,), cards={burn.key: burn},
                     enemy_attack=2, hand_size=1)
    state.block = 2
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
