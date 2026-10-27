from spire_rl.encoding.entity_encoder import mechanic_tokens
import math

from spire_rl.game import (CopyDieAbility, EffectType, EndTurn, Resource,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.relics import CAPTAINS_WHEEL, LOADED_DIE, RELICS


def test_captains_wheel_gives_three_block_only_on_locked_three():
    on_three = new_game(seed=4, deck=(), relics=(CAPTAINS_WHEEL,),
                        enemy_attack=4)
    off_three = new_game(seed=0, deck=(), relics=(CAPTAINS_WHEEL,),
                         enemy_attack=4)
    assert (on_three.enemy_roll, on_three.block) == (3, 3)
    assert (off_three.enemy_roll, off_three.block) == (6, 0)
    result = step(on_three, EndTurn())
    assert result.player_hp == on_three.player_hp - 1


def test_captains_wheel_encoder_links_die_three_to_block():
    assert RELICS[CAPTAINS_WHEEL.key] is CAPTAINS_WHEEL
    tokens = mechanic_tokens(CAPTAINS_WHEEL)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    block = next(t for t in tokens if t.effect_type == EffectType.GAIN_BLOCK)
    assert block.enemy_roll_condition == 1
    assert block.min_enemy_roll == block.max_enemy_roll
    assert block.amount == math.log1p(3)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK
               and t.resource == Resource.PLAYER_BLOCK
               and t.amount == math.log1p(3) for t in tokens) == 2


def test_captains_wheel_ability_can_be_copied_on_die_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, CAPTAINS_WHEEL),
                     enemy_attack=0)
    assert state.enemy_roll == 6
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 3
    assert copied.die_copy_any == 0


def test_copied_captains_wheel_block_absorbs_enemy_damage():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, CAPTAINS_WHEEL),
                     enemy_attack=4)
    assert state.enemy_roll == 6 and state.block == 0
    copied = step(state, CopyDieAbility(1))
    after_enemy = step(copied, EndTurn())
    assert after_enemy.player_hp == 29
