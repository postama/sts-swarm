import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CopyDieAbility, EffectType, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.relics import NILRYS_CODEX, RELICS, SUNDIAL


def test_sundial_gives_two_energy_on_die_two():
    for seed, roll in ((3, 1), (11, 2), (4, 3), (1, 4), (6, 5), (0, 6)):
        state = new_game(seed=seed, deck=(), relics=(SUNDIAL,), enemy_attack=0)
        assert state.enemy_roll == roll
        assert state.energy == state.max_energy + (2 if roll == 2 else 0)
    capped = new_game(seed=11, deck=(), relics=(SUNDIAL,),
                      enemy_attack=0, max_energy=5)
    assert capped.energy == 6


def test_sundial_can_be_copied_by_nilrys_on_die_four():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, SUNDIAL),
                     enemy_attack=0)
    assert state.enemy_roll == 4
    copied = step(state, CopyDieAbility(1))
    assert copied.energy == state.energy + 2
    assert copied.die_copy_two == 0


def test_sundial_encoder_marks_die_two_and_energy():
    assert RELICS[SUNDIAL.key] is SUNDIAL
    tokens = mechanic_tokens(SUNDIAL)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert any(t.kind == 30 and t.resource == Resource.DIE_ROLL for t in tokens)
    energy = [t for t in tokens if t.effect_type == EffectType.GAIN_ENERGY]
    assert len(energy) == 2
    assert all(t.amount == math.log1p(2) for t in energy)
    conditioned = [t for t in energy if t.enemy_roll_condition]
    assert len(conditioned) == 1
    assert conditioned[0].min_enemy_roll == math.log1p(2)
    assert conditioned[0].max_enemy_roll == math.log1p(2)
