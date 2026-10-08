from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import HAPPY_FLOWER, LOADED_DIE, RELICS


def test_happy_flower_gains_energy_on_three_or_four():
    for seed, roll, bonus in ((4, 3, 1), (1, 4, 1), (11, 2, 0)):
        state = new_game(seed=seed, deck=(), relics=(HAPPY_FLOWER,), enemy_attack=0)
        assert state.enemy_roll == roll
        assert state.energy == state.max_energy + bonus


def test_happy_flower_ability_can_be_copied_by_loaded_die():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, HAPPY_FLOWER),
                     enemy_attack=0)
    assert state.enemy_roll == 6
    copied = step(state, CopyDieAbility(1))
    assert copied.energy == state.energy + 1


def test_happy_flower_encoder_marks_die_range():
    assert RELICS[HAPPY_FLOWER.key] is HAPPY_FLOWER
    tokens = mechanic_tokens(HAPPY_FLOWER)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.effect_type == EffectType.GAIN_ENERGY for t in tokens) == 2
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll < t.max_enemy_roll
               for t in tokens)
