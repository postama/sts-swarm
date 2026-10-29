from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, EndTurn, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import LOADED_DIE, RELICS, TUNGSTEN_ROD


def test_tungsten_rod_gives_three_block_only_on_die_five():
    on_five = new_game(seed=6, deck=(), relics=(TUNGSTEN_ROD,))
    off_five = new_game(seed=4, deck=(), relics=(TUNGSTEN_ROD,))
    assert (on_five.enemy_roll, on_five.block) == (5, 3)
    assert (off_five.enemy_roll, off_five.block) == (3, 0)


def test_tungsten_rod_encoder_marks_die_five_and_block():
    assert RELICS[TUNGSTEN_ROD.key] is TUNGSTEN_ROD
    tokens = mechanic_tokens(TUNGSTEN_ROD)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    block = next(t for t in tokens if t.effect_type == EffectType.GAIN_BLOCK)
    assert block.enemy_roll_condition == 1
    assert block.min_enemy_roll == block.max_enemy_roll


def test_tungsten_rod_ability_can_be_copied_on_die_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, TUNGSTEN_ROD),
                     enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 3
    assert copied.die_copy_any == 0


def test_tungsten_rod_solo_block_absorbs_enemy_attack_before_hp():
    state = new_game(seed=6, deck=(), relics=(TUNGSTEN_ROD,), enemy_attack=4)
    assert state.block == 3
    result = step(state, EndTurn())
    assert result.player_hp == state.player_hp - 1
    assert result.block == 0
