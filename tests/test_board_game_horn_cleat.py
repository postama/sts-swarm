import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, Effect, EffectType, EndTurn,
                           PotionDefinition, Resource, Target, Trigger, UsePotion,
                           new_game, step)
from spire_rl.game.content.board_game.powers import TRIGGER_TWO_DIE_ABILITY
from spire_rl.game.content.board_game.relics import HORN_CLEAT, LOADED_DIE, RELICS


def test_horn_cleat_grants_one_block_on_rolls_one_and_two():
    for seed, expected_roll in ((3, 1), (11, 2), (4, 3)):
        state = new_game(seed=seed, deck=(), relics=(HORN_CLEAT,))
        assert state.enemy_roll == expected_roll
        assert state.block == (1 if expected_roll <= 2 else 0)


def test_horn_cleat_encoder_marks_die_range_and_block():
    assert RELICS[HORN_CLEAT.key] is HORN_CLEAT
    tokens = mechanic_tokens(HORN_CLEAT)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    block = next(t for t in tokens if t.effect_type == EffectType.GAIN_BLOCK)
    assert block.enemy_roll_condition == 1
    assert block.min_enemy_roll < block.max_enemy_roll
    assert sum(t.effect_type == EffectType.GAIN_BLOCK
               and t.resource == Resource.PLAYER_BLOCK
               and t.amount == math.log1p(1) for t in tokens) == 2


def test_horn_cleat_ability_can_be_copied_on_die_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, HORN_CLEAT),
                     enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 1
    assert copied.die_copy_any == 0


def test_horn_cleat_is_eligible_for_nilrys_two_ability_copy():
    apply = PotionDefinition("test-two-copy", (
        Effect(EffectType.APPLY_POWER, 1, Target.SELF,
               power=TRIGGER_TWO_DIE_ABILITY),
    ))
    state = new_game(seed=0, deck=(), relics=(HORN_CLEAT,),
                     potions=(apply,), enemy_attack=0)
    copied = step(step(state, UsePotion(0)), CopyDieAbility(0))
    assert copied.block == 1
    assert copied.die_copy_two == 0
    assert any(t.kind == 30 for t in mechanic_tokens(HORN_CLEAT))


def test_copied_horn_cleat_block_absorbs_one_enemy_damage():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, HORN_CLEAT),
                     enemy_attack=2)
    assert state.enemy_roll == 6 and state.block == 0
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 1
    after_enemy = step(copied, EndTurn())
    assert (after_enemy.player_hp, after_enemy.block) == (29, 0)
