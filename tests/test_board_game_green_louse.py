import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, GREEN_LOUSE_VARIANTS
from spire_rl.game.definitions import Effect, EffectType, Target, Trigger


def test_green_louse_summon_variants_have_source_die_mappings():
    assert [tuple(move.key for move in enemy.moves) for enemy in GREEN_LOUSE_VARIANTS] == [
        ("bite_1", "weaken", "bite_2"),
        ("bite_2", "bite_1", "weaken"),
    ]
    for enemy in GREEN_LOUSE_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert enemy.hp == 3
        assert any(token.trigger == Trigger.PRE_BATTLE for token in mechanic_tokens(enemy))


def test_green_louse_weakens_player_and_starts_with_curl_up():
    state = new_game(enemy=GREEN_LOUSE_VARIANTS[0])
    assert state.enemy_curl_up == 2
    state.enemy_move_index = 1
    after = step(state, EndTurn())
    assert (after.player_weak, after.player_hp) == (1, 30)
    assert GREEN_LOUSE_VARIANTS[0].moves[1].effects == (
        Effect(EffectType.APPLY_WEAK, 1, Target.PLAYER),)


@pytest.mark.parametrize("variant,move_index,expected_hp", (
    (0, 0, 10),
    (0, 2, 9),
    (1, 0, 9),
    (1, 1, 10),
))
def test_green_louse_bites_respect_block(variant, move_index, expected_hp):
    state = new_game(enemy=GREEN_LOUSE_VARIANTS[variant], player_hp=10)
    state.enemy_move_index = move_index
    state.block = 1
    attacked = step(state, EndTurn())
    assert (attacked.player_hp, attacked.block) == (expected_hp, 0)
