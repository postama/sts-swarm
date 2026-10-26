from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, Target, UsePotion, new_game, new_run,
                           step, use_run_potion)
from spire_rl.game.content.board_game.potions import BLOOD_POTION, POTIONS


def test_blood_potion_is_consumed_and_applies_its_effect():
    state = new_game(player_hp=3, player_max_hp=5, potions=(BLOOD_POTION,))
    result = step(state, UsePotion(0))
    assert result.player_hp == 5
    assert result.potions == []


def test_blood_potion_heals_two_outside_combat_and_caps_at_max_hp():
    state = new_run((), {}, player_hp=4, player_max_hp=5,
                    potions=(BLOOD_POTION,))
    used = use_run_potion(state, 0)
    assert used.player_hp == 5
    assert used.potions == ()
    assert state.player_hp == 4


def test_blood_potion_encodes_self_heal_amount():
    assert POTIONS[BLOOD_POTION.key] is BLOOD_POTION
    assert any(token.effect_type == EffectType.HEAL
               and token.target == Target.SELF and token.amount > 0
               for token in mechanic_tokens(BLOOD_POTION))
