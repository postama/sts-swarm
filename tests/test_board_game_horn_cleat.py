from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, new_game, step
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


def test_horn_cleat_ability_can_be_copied_on_die_six():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, HORN_CLEAT),
                     enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.block == 1
    assert copied.die_copy_any == 0
