import pytest

from spire_rl.game import IllegalAction, UsePotion, legal_actions, new_game, step
from spire_rl.game.definitions import Effect, EffectType, PotionDefinition, Target
from spire_rl.game.content.board_game.relics import BURNING_BLOOD
from spire_rl.encoding.entity_encoder import mechanic_tokens


def test_potion_is_one_use_free_action_and_clone_preserves_inventory():
    potion = PotionDefinition("heal", (Effect(EffectType.HEAL, 2, Target.SELF),))
    state = new_game(potions=(potion,), player_hp=3, player_max_hp=5)
    assert UsePotion(0) in legal_actions(state)
    result = step(state, UsePotion(0))
    assert (result.player_hp, result.energy, result.potions) == (5, 3, [])
    assert state.potions == [potion]
    with pytest.raises(IllegalAction):
        step(result, UsePotion(0))
    assert mechanic_tokens(potion)[1].entity_type == 4


def test_damage_potion_can_finish_combat_and_trigger_victory_relic():
    potion = PotionDefinition("fire", (Effect(EffectType.DEAL_DAMAGE, 4, Target.ENEMY),))
    state = new_game(potions=(potion,), relics=(BURNING_BLOOD,),
                     enemy_hp=4, player_hp=3, player_max_hp=5)
    result = step(state, UsePotion(0))
    assert (result.winner, result.player_hp, result.potions) == ("player", 4, [])
