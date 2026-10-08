from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import LOADED_DIE, RELICS, THE_BOOT
from spire_rl.game.definitions import DamageKind


def test_the_boot_damages_on_four_through_six():
    for seed, roll, hp in ((1, 4, 9), (6, 5, 9), (0, 6, 9), (4, 3, 10)):
        state = new_game(seed=seed, deck=(), relics=(THE_BOOT,),
                         enemy_hp=10, enemy_attack=0)
        assert (state.enemy_roll, state.enemy_hp) == (roll, hp)


def test_the_boot_damage_respects_block_and_can_be_copied():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, THE_BOOT),
                     enemy_hp=10, enemy_attack=0)
    assert state.enemy_hp == 9
    state.enemy_block = 1
    copied = step(state, CopyDieAbility(1))
    assert (copied.enemy_block, copied.enemy_hp) == (0, 9)


def test_the_boot_encoder_marks_die_range_and_thorns_damage():
    assert RELICS[THE_BOOT.key] is THE_BOOT
    tokens = mechanic_tokens(THE_BOOT)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    damage = [t for t in tokens if t.effect_type == EffectType.DEAL_DAMAGE]
    assert len(damage) == 2
    assert all(t.target == Target.ENEMY and t.damage_kind == DamageKind.THORNS
               for t in damage)
    assert any(t.enemy_roll_condition and t.min_enemy_roll < t.max_enemy_roll
               for t in damage)
