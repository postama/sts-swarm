from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, CopyDieAbility, EffectType,
                           EnemyDefinition, PlayCard, Target, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import LOADED_DIE, PEN_NIB, RELICS


def test_pen_nib_applies_one_vulnerable_on_five_only():
    on_five = new_game(seed=6, deck=(), relics=(PEN_NIB,), enemy_attack=0)
    off_five = new_game(seed=1, deck=(), relics=(PEN_NIB,), enemy_attack=0)
    assert (on_five.enemy_roll, on_five.enemy_vulnerable) == (5, 0)
    assert legal_actions(on_five) == (ChooseEnemyTarget(0),)
    assert step(on_five, ChooseEnemyTarget(0)).enemy_vulnerable == 1
    assert (off_five.enemy_roll, off_five.enemy_vulnerable) == (4, 0)


def test_pen_nib_vulnerable_doubles_next_attack_and_copy_can_reapply():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, PEN_NIB), enemy_hp=10, enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    copied = step(copied, ChooseEnemyTarget(0))
    assert copied.enemy_vulnerable == 1
    copied.hand = ["BGStrike_R"]
    attacked = step(copied, PlayCard(0))
    assert attacked.enemy_hp == 8
    assert attacked.enemy_vulnerable == 0


def test_pen_nib_chooses_which_enemy_receives_vulnerable():
    state = new_game(seed=6, deck=(), relics=(PEN_NIB,),
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    assert set(legal_actions(state)) == {ChooseEnemyTarget(0), ChooseEnemyTarget(1)}
    chosen = step(state, ChooseEnemyTarget(1))
    assert (chosen.enemy_vulnerable, chosen.enemy_members[1].vulnerable) == (0, 1)


def test_pen_nib_encoder_marks_die_five_and_vulnerable():
    assert RELICS[PEN_NIB.key] is PEN_NIB
    tokens = mechanic_tokens(PEN_NIB)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    status = [t for t in tokens if t.effect_type == EffectType.APPLY_VULNERABLE]
    assert len(status) == 2
    assert all(t.target == Target.CHOSEN_ENEMY for t in status)
    assert any(t.enemy_roll_condition and t.min_enemy_roll == t.max_enemy_roll
               for t in status)


def test_pen_nib_vulnerable_boost_is_absorbed_by_block_then_consumed():
    state = new_game(seed=6, deck=(), cards=CARDS, relics=(PEN_NIB,),
                     enemy_hp=10, enemy_attack=0)
    vulnerable = step(state, ChooseEnemyTarget(0))
    vulnerable.enemy_block = 2
    vulnerable.hand = ["BGStrike_R"]
    attacked = step(vulnerable, PlayCard(0))
    assert attacked.enemy_hp == 10
    assert attacked.enemy_block == 0
    assert attacked.enemy_vulnerable == 0
