"""Mugger's fourth turn escapes and deducts its Thievery amount."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           Target, new_game, step)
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


def test_mugger_defeated_through_block_before_escape_keeps_player_gold():
    strike = CardDefinition("defeat-mugger", 0, (
        Effect(EffectType.DEAL_DAMAGE, 14, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={strike.key: strike}, enemy=MUGGER,
                     player_hp=20, player_gold=3)
    for _ in range(3):
        state = step(state, EndTurn())
    assert (state.enemy_block, state.player_gold) == (2, 3)
    state.hand = [strike.key]
    defeated = step(state, PlayCard(0))
    assert (defeated.enemy_hp, defeated.player_gold, defeated.winner) == (
        0, 3, "player")


def test_mugger_escape_gold_loss_is_capped_at_player_gold():
    state = new_game(deck=(), enemy=MUGGER, player_hp=20, player_gold=1)
    for _ in range(4):
        state = step(state, EndTurn())
    assert (state.player_gold, state.winner) == (0, "escaped")
