"""Spiker's source-defined die halves, Thorns growth, and retaliation."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType, EndTurn,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIKER_VARIANTS
from spire_rl.game.content.board_game.enemies.spiker import make_spiker
from spire_rl.game.content.board_game.powers import SPIKER


@pytest.mark.parametrize("pattern", ("2T", "T2"))
def test_spiker_patterns_cover_die_halves(pattern):
    enemy = make_spiker(pattern)
    assert ENEMIES[enemy.key] is not None
    assert enemy.hp == 10
    assert [move.rolls for move in enemy.moves] == [(1, 2, 3), (4, 5, 6)]
    assert [move.key for move in enemy.moves] == [
        "attack_2" if symbol == "2" else "gain_thorns" for symbol in pattern]


def test_spiker_gains_thorns_and_attacks_for_two():
    enemy = SPIKER_VARIANTS[0]
    state = new_game(deck=(), enemy=enemy, player_hp=10)
    assert state.enemy_power_stacks[SPIKER.key] == 1
    state.enemy_move_index = 1
    buffed = step(state, EndTurn())
    assert buffed.enemy_power_stacks[SPIKER.key] == 2
    buffed.enemy_move_index = 0
    attacked = step(buffed, EndTurn())
    assert attacked.player_hp == 8


def test_spiker_skips_delayed_reflection_on_killing_attack_and_encodes_moves():
    attack = CardDefinition("test-kill-spiker", 0, (
        Effect(EffectType.DEAL_DAMAGE, 10, Target.ENEMY),),
        card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={attack.key: attack},
                     enemy=SPIKER_VARIANTS[1], player_hp=10)
    state.hand = [attack.key]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.player_hp, played.winner) == (0, 10, "player")
    tokens = mechanic_tokens(SPIKER_VARIANTS[1])
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)


def test_invalid_spiker_pattern():
    with pytest.raises(ValueError, match="pattern"):
        make_spiker("TT")
