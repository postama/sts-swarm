from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, RED_LOUSE_VARIANTS
from spire_rl.game.definitions import EffectType, Trigger


def test_red_louse_encounter_variants_and_die_tables():
    assert [(enemy.hp, tuple(move.key for move in enemy.moves)) for enemy in RED_LOUSE_VARIANTS] == [
        (3, ("strengthen", "bite_2", "bite_1")),
        (4, ("strengthen", "bite_2", "bite_2")),
        (3, ("bite_2", "bite_1", "strengthen")),
    ]
    for enemy in RED_LOUSE_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert [move.rolls for move in enemy.moves] == [(1, 2), (3, 4), (5, 6)]
        assert any(token.trigger == Trigger.PRE_BATTLE for token in mechanic_tokens(enemy))


def test_red_louse_curl_up_and_strength_move():
    state = new_game(enemy=RED_LOUSE_VARIANTS[0])
    assert (state.enemy_hp, state.enemy_curl_up) == (3, 2)
    assert state.enemy_power_stacks == {"BGCurl Up": 1}
    state.enemy_move_index = 0
    next_state = step(state, EndTurn())
    assert (next_state.enemy_strength, next_state.player_hp) == (1, 30)
    assert any(effect.type == EffectType.DEAL_DAMAGE and effect.amount == 2
               for effect in RED_LOUSE_VARIANTS[0].moves[1].effects)
