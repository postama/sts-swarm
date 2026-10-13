"""Looter only takes gold when its final escape move resolves."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, LOOTER_VARIANTS
from spire_rl.game.content.board_game.enemies.looter import make_looter
from spire_rl.game.content.board_game.powers import THIEVERY


@pytest.mark.parametrize("enemy,hp", tuple(zip(LOOTER_VARIANTS, (9, 7, 10))))
def test_looter_attacks_blocks_then_escapes_with_two_gold(enemy, hp):
    state = new_game(deck=(), enemy=enemy, player_hp=20, player_gold=3)
    assert (state.enemy_hp, state.enemy_power_stacks[THIEVERY.key]) == (hp, 2)
    first = step(state, EndTurn())
    assert (first.player_hp, first.player_gold, first.enemy_attack) == (18, 3, 3)
    second = step(first, EndTurn())
    assert (second.player_hp, second.player_gold,
            second.enemy_block, second.enemy_attack) == (15, 3, 1, 0)
    escaped = step(second, EndTurn())
    assert (escaped.player_gold, escaped.enemy_hp,
            escaped.winner) == (1, hp, "escaped")


def test_looter_variants_encode_escape_and_gold_power():
    assert {enemy.key for enemy in LOOTER_VARIANTS} == {
        "BGLooter", "BGLooter_a7", "BGLooter_hard"}
    for enemy in LOOTER_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert any(token.effect_type == EffectType.ESCAPE
                   and token.target == Target.ENEMY for token in tokens)
        assert any(token.kind == 137 for token in tokens)
        assert SemanticEntityEncoder()(enemy).shape == (64,)


def test_looter_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_looter(-1)
