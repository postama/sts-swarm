from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.relics import (MERCURY_HOURGLASS,
                                                     NILRYS_CODEX, RELICS)
from spire_rl.game.definitions import DamageKind


def test_mercury_hourglass_damages_on_one_or_two_only():
    for seed, roll, damage in ((3, 1, 1), (11, 2, 1), (4, 3, 0)):
        state = new_game(seed=seed, deck=(), relics=(MERCURY_HOURGLASS,),
                         enemy_hp=10, enemy_attack=0)
        assert state.enemy_roll == roll
        assert state.enemy_hp == 10 - damage


def test_mercury_hourglass_can_be_copied_by_nilrys():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, MERCURY_HOURGLASS),
                     enemy_hp=10, enemy_attack=0)
    assert state.enemy_roll == 4
    copied = step(state, CopyDieAbility(1))
    assert copied.enemy_hp == 9
    assert copied.die_copy_two == 0


def test_mercury_hourglass_encodes_roll_and_damage_kind():
    assert RELICS[MERCURY_HOURGLASS.key] is MERCURY_HOURGLASS
    tokens = mechanic_tokens(MERCURY_HOURGLASS)
    damage = [t for t in tokens if t.effect_type == EffectType.DEAL_DAMAGE]
    assert len(damage) == 2
    assert all(t.target == Target.ALL_ENEMIES and t.damage_kind == DamageKind.THORNS
               for t in damage)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll < t.max_enemy_roll
               for t in damage)
    assert any(t.kind == 30 for t in tokens)
