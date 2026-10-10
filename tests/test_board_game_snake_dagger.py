from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SNAKE_DAGGER


def test_snake_dagger_attacks_then_suicides_after_second_attack():
    state = new_game(deck=(), enemy=SNAKE_DAGGER)
    assert (state.enemy_hp, state.enemy_attack) == (5, 2)
    first = step(state, EndTurn())
    assert (first.player_hp, first.enemy_hp, first.enemy_attack) == (28, 5, 5)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_hp, second.winner) == (23, 0, "player")


def test_snake_dagger_second_hit_respects_block_before_self_defeat():
    state = new_game(deck=(), enemy=SNAKE_DAGGER, enemy_attack=0)
    first = step(state, EndTurn())
    first.block = 5
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_hp, second.winner) == (28, 0, "player")


def test_snake_dagger_encodes_both_hits_and_self_defeat():
    assert ENEMIES[SNAKE_DAGGER.key] is SNAKE_DAGGER
    tokens = mechanic_tokens(SNAKE_DAGGER)
    assert sum(t.kind == 22 for t in tokens) == 2
    assert [t.effect_type for t in tokens if t.effect_type] == [
        EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE,
        EffectType.DEFEAT_SELF,
    ]
