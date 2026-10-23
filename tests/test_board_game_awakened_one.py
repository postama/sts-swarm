"""Pinned source: BGAwakenedOne.java and its Curiosity power."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Resource, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.enemies import AWAKENED_ONE_VARIANTS, ENEMIES
from spire_rl.game.content.board_game.enemies.awakened_one import make_awakened_one
from spire_rl.game.content.board_game.powers import CURIOSITY
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,soul,echo", (
    (0, 5, 7), (10, 6, 6),
))
def test_awakened_one_source_values_and_phase_moves(ascension, soul, echo):
    enemy = make_awakened_one(ascension)
    assert ENEMIES[enemy.key] == enemy
    assert enemy.hp == 50
    assert [move.key for move in enemy.scripted_moves] == [
        "slash", "soul_strike", "double_strike",
        "dark_echo", "sludge", "double_tackle",
    ]
    assert enemy.scripted_moves[1].effects[0].amount == soul
    assert enemy.scripted_moves[3].effects[0].amount == echo
    assert enemy.on_lethal_move.key == "rebirth"
    assert enemy.on_lethal_move.next_move_index == 3
    assert len(enemy.on_lethal_move.effects) == (2 if ascension >= 10 else 1)


def test_awakened_one_first_phase_cycle_and_curiosity():
    power_card = CardDefinition("test-power", 0, (), power=True)
    state = new_game(deck=(), cards={power_card.key: power_card},
                     enemy=AWAKENED_ONE_VARIANTS[0], player_hp=100)
    assert state.enemy_power_stacks[CURIOSITY.key] == 1
    state.hand = [power_card.key]
    state = step(state, PlayCard(0))
    assert (state.powers_played_this_combat, state.enemy_strength) == (1, 0)
    assert state.enemy_attack == 4
    for expected_move in (1, 2, 0):
        state = step(state, EndTurn())
        assert state.enemy_move_index == expected_move
    assert state.player_hp == 84  # 4, 6, then two 3-damage hits


def test_high_ascension_rebirth_clears_powers_then_uses_power_count():
    power_card = CardDefinition("test-power", 0, (), power=True)
    state = new_game(deck=(), cards={power_card.key: power_card},
                     enemy=AWAKENED_ONE_VARIANTS[1], player_hp=100)
    state.hand = [power_card.key]
    state = step(state, PlayCard(0))
    assert state.enemy_strength == 0  # Curiosity is a live attack bonus.
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 50, Target.ENEMY))
    assert state.enemy_hp == 0
    assert state.enemy_pending_lethal_move
    assert state.enemy_strength == 0
    assert not state.enemy_power_stacks
    assert state.enemy_override_move.key == "rebirth"
    state = step(state, EndTurn())
    assert not state.enemy_pending_lethal_move
    assert (state.enemy_hp, state.enemy_strength) == (50, 1)
    assert (state.enemy_move_index, state.enemy_attack) == (3, 7)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_move_index) == (93, 4)
    state.cards["filler"] = CardDefinition("filler", 0, ())
    state.draw_pile = ["filler"] * 10
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_move_index) == (88, 5)
    assert state.discard_pile.count("BGVoidCard") == 2
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength,
            state.enemy_move_index) == (80, 2, 3)
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 50, Target.ENEMY))
    assert (state.enemy_hp, state.winner) == (0, "player")


def test_base_ascension_rebirth_does_not_gain_power_count_strength():
    state = new_game(deck=(), enemy=AWAKENED_ONE_VARIANTS[0])
    state.powers_played_this_combat = 3
    _resolve(state, Effect(EffectType.DEAL_DAMAGE, 50, Target.ENEMY))
    state = step(state, EndTurn())
    assert (state.enemy_hp, state.enemy_strength, state.enemy_attack) == (50, 0, 7)


def test_awakened_one_model_inputs_include_rebirth_and_power_count():
    tokens = mechanic_tokens(AWAKENED_ONE_VARIANTS[1])
    assert any(token.kind == 169 and token.trigger == Trigger.LETHAL_HP_LOSS
               for token in tokens)
    assert any(token.kind == 180 and token.trigger == Trigger.ENEMY_TURN
               for token in tokens)
    assert any(token.effect_type == EffectType.CLEAR_ALL_ENEMY_POWERS
               for token in tokens)
    assert any(token.resource == Resource.POWERS_PLAYED_THIS_COMBAT
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.ADD_TO_DISCARD
               and token.target == Target.PLAYER for token in tokens)
    assert any(token.resource == Resource.PLAYER_POWERS_IN_PLAY
               and token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert SemanticEntityEncoder()(AWAKENED_ONE_VARIANTS[1]).shape == (64,)


def test_awakened_one_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_awakened_one(21)
