from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, UsePotion, new_game, step
from spire_rl.game.content.board_game.potions import CUNNING_POTION, POTIONS


def test_cunning_potion_throws_three_free_shivs_without_accuracy_or_tokens():
    state = new_game(deck=(), potions=(CUNNING_POTION,), enemy_hp=20, enemy_attack=0)
    state.shivs = 2
    state.shiv_damage_bonus = 3
    state.player_strength = 1
    after = step(state, UsePotion(0))
    assert (after.enemy_hp, after.shivs, after.potions) == (14, 2, [])
    assert (after.attacks_played_this_turn, after.cards_played_this_turn) == (3, 0)
    assert state.potions == [CUNNING_POTION]


def test_cunning_potion_registered_and_encodes_three_virtual_attacks():
    assert POTIONS[CUNNING_POTION.key] is CUNNING_POTION
    tokens = mechanic_tokens(CUNNING_POTION)
    assert any(token.effect_type == EffectType.PLAY_VIRTUAL_ATTACK for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
