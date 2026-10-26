from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import BLOCK_POTION, POTIONS


def test_block_potion_is_consumed_and_applies_its_effect():
    state = new_game(potions=(BLOCK_POTION,))
    result = step(state, UsePotion(0))
    assert result.block == 2
    assert result.potions == []


def test_block_potion_absorbs_damage_and_ignores_card_dexterity():
    state = new_game(deck=(), potions=(BLOCK_POTION,), enemy_attack=3)
    state.player_hp = 10
    state.player_dexterity = 2
    protected = step(state, UsePotion(0))
    assert protected.block == 2
    ended = step(protected, EndTurn())
    assert ended.player_hp == 9


def test_block_potion_encodes_any_player_target():
    assert POTIONS[BLOCK_POTION.key] is BLOCK_POTION
    tokens = mechanic_tokens(BLOCK_POTION)
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ANY_PLAYER and token.amount > 0
               for token in tokens)
