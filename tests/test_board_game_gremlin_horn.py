import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CopyDieAbility, EffectType, Resource, Trigger,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import GREMLIN_HORN, LOADED_DIE, RELICS


def test_gremlin_horn_draws_on_four_and_gains_energy_on_five():
    for seed, roll, hand_size, bonus_energy in ((6, 4, 2, 0), (13, 5, 1, 1),
                                                 (4, 3, 1, 0)):
        state = new_game(seed=seed, deck=("BGStrike_R",) * 5, cards=CARDS,
                         hand_size=1, relics=(GREMLIN_HORN,), enemy_attack=0)
        assert (state.enemy_roll, len(state.hand), state.energy) == (
            roll, hand_size, state.max_energy + bonus_energy)


def test_gremlin_horn_wildcard_copy_offers_draw_or_energy():
    state = new_game(seed=0, deck=(), cards=CARDS,
                     relics=(LOADED_DIE, GREMLIN_HORN), enemy_attack=0)
    state.draw_pile = ["BGStrike_R"]
    assert CopyDieAbility(1, 0) in legal_actions(state)
    assert CopyDieAbility(1, 1) in legal_actions(state)
    drawn = step(state, CopyDieAbility(1, 0))
    energized = step(state, CopyDieAbility(1, 1))
    assert drawn.hand == ["BGStrike_R"]
    assert drawn.energy == state.energy
    assert energized.hand == []
    assert energized.energy == state.energy + 1


def test_gremlin_horn_encoder_marks_two_rolled_effects_and_choice():
    assert RELICS[GREMLIN_HORN.key] is GREMLIN_HORN
    tokens = mechanic_tokens(GREMLIN_HORN)
    assert any(t.trigger == Trigger.DIE_LOCK for t in tokens)
    assert sum(t.kind == 31 for t in tokens) == 2
    assert sum(t.effect_type == EffectType.DRAW_CARDS
               and t.resource == Resource.DRAW_PILE_CARDS
               and t.amount == math.log1p(1) for t in tokens) == 2
    assert sum(t.effect_type == EffectType.GAIN_ENERGY
               and t.resource == Resource.ENERGY
               and t.amount == math.log1p(1) for t in tokens) == 2
    rolled = [t for t in tokens if t.enemy_roll_condition == 1]
    assert len(rolled) == 2
    assert all(t.min_enemy_roll == t.max_enemy_roll for t in rolled)
    assert rolled[0].min_enemy_roll != rolled[1].min_enemy_roll


def test_gremlin_horn_copied_draw_respects_no_draw():
    copied = new_game(seed=0, deck=(), cards=CARDS,
                      relics=(LOADED_DIE, GREMLIN_HORN), enemy_attack=0)
    copied.no_draw = True
    copied.draw_pile = ["BGStrike_R"]
    after = step(copied, CopyDieAbility(1, 0))
    assert after.hand == []
    assert after.draw_pile == ["BGStrike_R"]
    assert after.die_copy_any == 0
