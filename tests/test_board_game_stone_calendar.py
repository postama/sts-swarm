from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, CopyDieAbility, EffectType,
                           EnemyDefinition, Target, Trigger, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.relics import LOADED_DIE, RELICS, STONE_CALENDAR
from spire_rl.game.definitions import DamageKind


def test_stone_calendar_deals_four_on_die_four_only():
    on_four = new_game(seed=1, deck=(), relics=(STONE_CALENDAR,),
                       enemy_hp=10, enemy_attack=0)
    off_four = new_game(seed=11, deck=(), relics=(STONE_CALENDAR,),
                        enemy_hp=10, enemy_attack=0)
    assert (on_four.enemy_roll, on_four.enemy_hp) == (4, 10)
    assert legal_actions(on_four) == (ChooseEnemyTarget(0),)
    assert step(on_four, ChooseEnemyTarget(0)).enemy_hp == 6
    assert (off_four.enemy_roll, off_four.enemy_hp) == (2, 10)


def test_stone_calendar_ability_can_be_copied():
    state = new_game(seed=0, deck=(), relics=(LOADED_DIE, STONE_CALENDAR),
                     enemy_hp=10, enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.enemy_hp == state.enemy_hp
    assert step(copied, ChooseEnemyTarget(0)).enemy_hp == state.enemy_hp - 4


def test_stone_calendar_chooses_between_living_enemies():
    state = new_game(seed=1, deck=(), relics=(STONE_CALENDAR,),
                     enemies=(EnemyDefinition("first", 9, 0),
                              EnemyDefinition("second", 9, 0)))
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(state, ChooseEnemyTarget(1))
    assert (chosen.enemy_hp, chosen.enemy_members[1].hp) == (9, 5)


def test_stone_calendar_encoder_marks_roll_and_thorns_damage():
    assert RELICS[STONE_CALENDAR.key] is STONE_CALENDAR
    tokens = mechanic_tokens(STONE_CALENDAR)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    damage = [t for t in tokens if t.effect_type == EffectType.DEAL_DAMAGE]
    assert len(damage) == 2
    assert all(t.target == Target.CHOSEN_ENEMY and t.damage_kind == DamageKind.THORNS
               for t in damage)
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll == t.max_enemy_roll
               for t in damage)


def test_stone_calendar_damage_uses_block_but_ignores_player_strength():
    state = new_game(seed=1, deck=(), relics=(STONE_CALENDAR,),
                     enemy_hp=10, enemy_attack=0)
    state.enemy_block = 2
    state.player_strength = 3
    resolved = step(state, ChooseEnemyTarget(0))
    assert resolved.enemy_block == 0
    assert resolved.enemy_hp == 8
