from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, PlayCard, Target,
                           Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import LOADED_DIE, PEN_NIB, RELICS


def test_pen_nib_applies_one_vulnerable_on_five_only():
    on_five = new_game(seed=6, deck=(), relics=(PEN_NIB,), enemy_attack=0)
    off_five = new_game(seed=1, deck=(), relics=(PEN_NIB,), enemy_attack=0)
    assert (on_five.enemy_roll, on_five.enemy_vulnerable) == (5, 1)
    assert (off_five.enemy_roll, off_five.enemy_vulnerable) == (4, 0)


def test_pen_nib_vulnerable_doubles_next_attack_and_copy_can_reapply():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, PEN_NIB), enemy_hp=10, enemy_attack=0)
    copied = step(state, CopyDieAbility(1))
    assert copied.enemy_vulnerable == 1
    copied.hand = ["BGStrike_R"]
    attacked = step(copied, PlayCard(0))
    assert attacked.enemy_hp == 8
    assert attacked.enemy_vulnerable == 0


def test_pen_nib_encoder_marks_die_five_and_vulnerable():
    assert RELICS[PEN_NIB.key] is PEN_NIB
    tokens = mechanic_tokens(PEN_NIB)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    status = [t for t in tokens if t.effect_type == EffectType.APPLY_VULNERABLE]
    assert len(status) == 2
    assert all(t.target == Target.ENEMY for t in status)
    assert any(t.enemy_roll_condition and t.min_enemy_roll == t.max_enemy_roll
               for t in status)
