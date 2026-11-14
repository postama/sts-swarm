from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, EnemyDefinition, new_game, step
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


def test_snake_dagger_suicide_keeps_living_ally_in_combat():
    state = new_game(deck=(), enemies=(SNAKE_DAGGER,
                                       EnemyDefinition("dagger_ally", 5, 0)))
    after = step(step(state, EndTurn()), EndTurn())
    assert (after.enemy_members[0].hp, after.enemy_members[1].hp) == (0, 5)
    assert after.winner is None


def test_snake_dagger_encodes_both_hits_and_self_defeat():
    assert ENEMIES[SNAKE_DAGGER.key] is SNAKE_DAGGER
    tokens = mechanic_tokens(SNAKE_DAGGER)
    assert sum(t.kind == 22 for t in tokens) == 2
    assert [t.effect_type for t in tokens if t.effect_type] == [
        EffectType.DEAL_DAMAGE, EffectType.DEAL_DAMAGE,
        EffectType.DEFEAT_SELF,
    ]
