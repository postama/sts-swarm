from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, TEST_LOUSE_VARIANTS
from spire_rl.game.definitions import EffectType, Trigger


def test_test_louse_variants_follow_source_die_patterns():
    assert [tuple(move.key for move in enemy.moves)
            for enemy in TEST_LOUSE_VARIANTS] == [
                ("bite_1", "weaken", "bite_2"),
                ("bite_2", "bite_1", "weaken"),
            ]
    for enemy in TEST_LOUSE_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert enemy.hp == 3
        assert [move.rolls for move in enemy.moves] == [
            (1, 2), (3, 4), (5, 6)]
        assert any(token.trigger == Trigger.PRE_BATTLE
                   for token in mechanic_tokens(enemy))
        assert SemanticEntityEncoder()(enemy).shape == (64,)


def test_test_louse_curl_up_weak_and_bite():
    enemy = TEST_LOUSE_VARIANTS[0]
    state = new_game(enemy=enemy)
    assert state.enemy_curl_up == 2
    state.enemy_move_index = 1
    weakened = step(state, EndTurn())
    assert (weakened.player_weak, weakened.player_hp) == (1, 30)
    assert enemy.moves[0].effects[0].type == EffectType.DEAL_DAMAGE
    assert enemy.moves[2].effects[0].amount == 2
    alternate = new_game(enemy=TEST_LOUSE_VARIANTS[1])
    alternate.enemy_move_index = 0
    bitten = step(alternate, EndTurn())
    assert bitten.player_hp == 28  # 21W pattern starts with a 2-damage bite
