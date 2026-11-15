import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, Resource, Stance, Target, Trigger,
                           new_game, step)
from spire_rl.game.content.board_game.powers import LIKE_WATER, POWERS
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize(("stance", "stacks", "lost_hp"), (
    (Stance.NEUTRAL, 1, 2),
    (Stance.WRATH, 1, 3),
    (Stance.CALM, 1, 1),
    (Stance.CALM, 2, 0),
))
def test_like_water_blocks_enemy_attack_at_end_of_turn(stance, stacks, lost_hp):
    state = new_game(deck=(), enemy_attack=2)
    state.stance = stance
    _resolve(state, Effect(EffectType.APPLY_POWER, stacks, Target.SELF,
                           power=LIKE_WATER))
    ended = step(state, EndTurn())
    assert ended.player_hp == state.player_hp - lost_hp
    assert ended.power_stacks[LIKE_WATER.key] == stacks


def test_like_water_encodes_pre_card_timing_calm_condition_and_block():
    assert POWERS[LIKE_WATER.key] is LIKE_WATER
    tokens = mechanic_tokens(LIKE_WATER)
    assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
    assert any(token.kind == 80 and token.resource == Resource.PLAYER_STANCE
               and token.stance == Stance.CALM for token in tokens)
    assert any(token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK
               for token in tokens)


def test_like_water_checks_calm_before_end_turn_card_changes_stance():
    exits_calm = CardDefinition("end-turn-exit-calm", 0, (), playable=False,
                                card_kind=CardKind.STATUS, end_turn_effects=(
                                    Effect(EffectType.CHANGE_STANCE, 0,
                                           Target.SELF, stance=Stance.NEUTRAL),
                                ))
    state = new_game(deck=(), cards={exits_calm.key: exits_calm},
                     enemy_attack=2)
    state.stance = Stance.CALM
    state.hand = [exits_calm.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=LIKE_WATER))
    ended = step(state, EndTurn())
    assert (ended.stance, ended.player_hp) == (Stance.NEUTRAL,
                                               state.player_hp - 1)


def test_like_water_source_caps_stacks_at_999():
    state = new_game(deck=(), enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_POWER, 1200, Target.SELF,
                           power=LIKE_WATER))
    assert state.power_stacks[LIKE_WATER.key] == 999
    tokens = mechanic_tokens(LIKE_WATER)
    assert any(token.kind == 29 and token.amount == math.log1p(999)
               for token in tokens)
