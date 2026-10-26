from spire_rl.encoding.entity_encoder import mechanic_tokens
import math

from spire_rl.game import (CopyDieAbility, EffectType, Resource, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import INK_BOTTLE, LOADED_DIE, RELICS


def test_ink_bottle_draws_on_five_and_six_only():
    for seed, roll, draw in ((13, 5, 1), (10, 6, 1), (4, 3, 0)):
        state = new_game(seed=seed, deck=("BGStrike_R",) * 5, cards=CARDS,
                         hand_size=1, relics=(INK_BOTTLE,), enemy_attack=0)
        assert state.enemy_roll == roll
        assert len(state.hand) == 1 + draw


def test_ink_bottle_ability_can_be_copied():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, INK_BOTTLE), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    copied = step(state, CopyDieAbility(1))
    assert copied.hand == ["BGStrike_R"]
    assert copied.die_copy_any == 0


def test_ink_bottle_encoder_marks_die_range_and_draw():
    assert RELICS[INK_BOTTLE.key] is INK_BOTTLE
    tokens = mechanic_tokens(INK_BOTTLE)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.effect_type == EffectType.DRAW_CARDS
               and t.resource == Resource.DRAW_PILE_CARDS
               and t.amount == math.log1p(1) for t in tokens) == 2
    assert any(t.enemy_roll_condition == 1 and t.min_enemy_roll < t.max_enemy_roll
               for t in tokens)


def test_copied_ink_bottle_draw_respects_no_draw():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, INK_BOTTLE), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    state.no_draw = True
    copied = step(state, CopyDieAbility(1))
    assert copied.hand == []
    assert copied.draw_pile == ["BGStrike_R"]
    assert copied.die_copy_any == 0
