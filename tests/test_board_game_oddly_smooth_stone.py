from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, EndTurn, Resource,
                           Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.relics import (LOADED_DIE,
                                                     ODDLY_SMOOTH_STONE, RELICS)


def test_oddly_smooth_stone_gains_two_block_on_four_only():
    on_four = new_game(seed=1, deck=(), relics=(ODDLY_SMOOTH_STONE,))
    off_four = new_game(seed=11, deck=(), relics=(ODDLY_SMOOTH_STONE,))
    assert (on_four.enemy_roll, on_four.block) == (4, 2)
    assert (off_four.enemy_roll, off_four.block) == (2, 0)


def test_oddly_smooth_stone_ability_can_be_copied():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, ODDLY_SMOOTH_STONE),
                     enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.block == state.block + 2


def test_oddly_smooth_stone_block_absorbs_enemy_attack():
    state = new_game(seed=1, deck=(), relics=(ODDLY_SMOOTH_STONE,),
                     enemy_attack=2)
    assert (state.enemy_roll, state.block) == (4, 2)
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (state.player_hp, 0)


def test_oddly_smooth_stone_encoder_marks_four_and_block():
    assert RELICS[ODDLY_SMOOTH_STONE.key] is ODDLY_SMOOTH_STONE
    tokens = mechanic_tokens(ODDLY_SMOOTH_STONE)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_BLOCK for t in tokens) == 2
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll == t.max_enemy_roll
               and t.target == Target.SELF
               and t.resource == Resource.PLAYER_BLOCK for t in tokens)
