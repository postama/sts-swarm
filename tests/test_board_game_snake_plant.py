from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SNAKE_PLANT
from spire_rl.game.content.board_game.enemies.snake_plant import (
    ASCENSION_7, make_snake_plant)


def test_snake_plant_chomps_twice_or_applies_weak():
    state = new_game(deck=(), enemy=SNAKE_PLANT)
    assert state.enemy_hp == 17
    state.enemy_move_index = 0
    state.block = 3
    chomped = step(state, EndTurn())
    assert (chomped.player_hp, chomped.block, chomped.player_weak) == (28, 0, 0)

    weak_state = state.clone()
    weak_state.enemy_move_index = 1
    weak_state.block = 0
    weakened = step(weak_state, EndTurn())
    assert (weakened.player_hp, weakened.player_weak) == (30, 2)


def test_snake_plant_strength_scales_each_hit_after_first_consumes_block():
    state = new_game(deck=(), enemy=SNAKE_PLANT)
    state.enemy_move_index = 0
    state.enemy_strength = 1
    state.block = 4
    after = step(state, EndTurn())
    assert (after.player_hp, after.block) == (27, 0)


def test_snake_plant_die_faces_and_hit_order_are_encoded():
    assert ENEMIES[SNAKE_PLANT.key] is SNAKE_PLANT
    assert [move.rolls for move in SNAKE_PLANT.moves] == [
        (1, 2, 3, 4), (5, 6)]
    tokens = mechanic_tokens(SNAKE_PLANT)
    hits = [token for token in tokens if token.effect_type == EffectType.DEAL_DAMAGE
            and token.target == Target.PLAYER]
    assert len(hits) == 2 and hits[0].amount > hits[1].amount
    assert any(token.effect_type == EffectType.APPLY_WEAK
               and token.target == Target.PLAYER for token in tokens)


def test_ascension_seven_snake_plant_changes_only_second_hit_to_area_damage():
    assert make_snake_plant(6) is SNAKE_PLANT
    assert make_snake_plant(7) is ASCENSION_7
    assert ENEMIES[ASCENSION_7.key] is ASCENSION_7
    assert ASCENSION_7.moves[0].effects[0].target == Target.PLAYER
    assert ASCENSION_7.moves[0].effects[1].target == Target.ALL_PLAYERS

    state = new_game(deck=(), enemy=ASCENSION_7)
    state.enemy_move_index = 0
    state.block = 3
    after = step(state, EndTurn())
    assert after.player_hp == state.player_hp - 2
    tokens = mechanic_tokens(ASCENSION_7)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens)
