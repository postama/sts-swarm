"""Mugger's fourth turn escapes and deducts its Thievery amount."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, MUGGER
from spire_rl.game.content.board_game.powers import THIEVERY


def test_mugger_attacks_three_times_then_escapes_with_gold():
    state = new_game(deck=(), enemy=MUGGER, player_hp=20, player_gold=4)
    assert (state.enemy_hp, state.enemy_power_stacks[THIEVERY.key]) == (12, 2)
    first = step(state, EndTurn())
    assert (first.player_hp, first.enemy_block, first.player_gold) == (18, 1, 4)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_block, second.player_gold) == (16, 0, 4)
    third = step(second, EndTurn())
    assert (third.player_hp, third.enemy_block, third.player_gold) == (12, 2, 4)
    escaped = step(third, EndTurn())
    assert (escaped.player_gold, escaped.enemy_hp, escaped.winner) == (2, 12, "escaped")


def test_mugger_encodes_attacks_block_and_escape():
    assert ENEMIES[MUGGER.key] is MUGGER
    tokens = mechanic_tokens(MUGGER)
    assert sum(token.kind == 22 for token in tokens) == 4
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.effect_type == EffectType.ESCAPE
               and token.target == Target.ENEMY for token in tokens)
    assert any(token.kind == 137 for token in tokens)
    assert SemanticEntityEncoder()(MUGGER).shape == (64,)
