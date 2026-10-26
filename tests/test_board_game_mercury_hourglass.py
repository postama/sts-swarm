from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, CopyDieAbility, EffectType,
                           EnemyDefinition, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.relics import (MERCURY_HOURGLASS,
                                                     NILRYS_CODEX, RELICS)
from spire_rl.game.definitions import DamageKind


def test_mercury_hourglass_damages_on_one_or_two_only():
    for seed, roll, damage in ((3, 1, 1), (11, 2, 1), (4, 3, 0)):
        state = new_game(seed=seed, deck=(), relics=(MERCURY_HOURGLASS,),
                         enemy_hp=10, enemy_attack=0)
        assert state.enemy_roll == roll
        if damage:
            assert legal_actions(state) == (ChooseEnemyTarget(0),)
            state = step(state, ChooseEnemyTarget(0))
        assert state.enemy_hp == 10 - damage


def test_mercury_hourglass_can_be_copied_by_nilrys():
    state = new_game(seed=1, deck=(), relics=(NILRYS_CODEX, MERCURY_HOURGLASS),
                     enemy_hp=10, enemy_attack=0)
    assert state.enemy_roll == 4
    copied = step(state, CopyDieAbility(1))
    assert legal_actions(copied) == (ChooseEnemyTarget(0),)
    copied = step(copied, ChooseEnemyTarget(0))
    assert copied.enemy_hp == 9
    assert copied.die_copy_two == 0


def test_mercury_hourglass_chooses_one_row():
    enemies = tuple(EnemyDefinition(f"hourglass-row-{index}", 5, 0)
                    for index in range(3))
    state = new_game(seed=3, deck=(), relics=(MERCURY_HOURGLASS,),
                     enemies=enemies, enemy_rows=(0, 1, 1))
    assert legal_actions(state) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    selected = step(state, ChooseEnemyTarget(1))
    assert [member.hp for member in selected.enemy_members] == [5, 4, 4]


def test_mercury_hourglass_encodes_roll_and_damage_kind():
    assert RELICS[MERCURY_HOURGLASS.key] is MERCURY_HOURGLASS
    tokens = mechanic_tokens(MERCURY_HOURGLASS)
    damage = [t for t in tokens if t.effect_type == EffectType.DEAL_DAMAGE]
    assert len(damage) == 2
    assert all(t.target == Target.CHOSEN_ENEMY_ROW
               and t.damage_kind == DamageKind.THORNS
               for t in damage)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll < t.max_enemy_roll
               for t in damage)
    assert any(t.kind == 30 for t in tokens)


def test_copied_mercury_hourglass_chooses_row_and_resolves_block():
    enemies = tuple(EnemyDefinition(f"copied-hourglass-{index}", 5, 0)
                    for index in range(3))
    state = new_game(seed=1, deck=(),
                     relics=(NILRYS_CODEX, MERCURY_HOURGLASS),
                     enemies=enemies, enemy_rows=(0, 1, 1))
    assert state.enemy_roll == 4
    state.enemy_members[0].block = 1
    state.enemy_block = 1
    state.enemy_members[1].block = 1
    copied = step(state, CopyDieAbility(1))
    assert set(legal_actions(copied)) == {
        ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    selected = step(copied, ChooseEnemyTarget(1))
    assert [(member.hp, member.block) for member in selected.enemy_members] == [
        (5, 1), (5, 0), (4, 0)]
