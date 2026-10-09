from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SNAKE_PLANT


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
