import math

from spire_rl.encoding import SemanticEntityEncoder
from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EndTurn, EnemyDefinition, Resource, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIKE_SLIME_MEDIUM_VARIANTS
from spire_rl.game.content.board_game.enemies.spike_slime_medium import make_spike_slime_medium
from spire_rl.game.definitions import EffectType


def test_medium_spike_slime_variants_match_source_die_tables():
    assert [tuple(move.key for move in enemy.moves) for enemy in SPIKE_SLIME_MEDIUM_VARIANTS] == [
        ("tackle_2", "spit_dazed", "lick_vulnerable"),
        ("lick_vulnerable", "tackle_2", "spit_dazed"),
        ("spit_dazed", "lick_vulnerable", "tackle_2"),
        ("lick_vulnerable", "spit_dazed", "tackle_2"),
    ]
    for enemy in SPIKE_SLIME_MEDIUM_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert enemy.hp == 5
        assert [move.rolls for move in enemy.moves] == [(1, 2), (3, 4), (5, 6)]
        assert [move.key for move in enemy.moves if move.acts_last] == [
            "lick_vulnerable"]


def test_medium_spike_slime_dazed_and_vulnerable_moves():
    enemy = SPIKE_SLIME_MEDIUM_VARIANTS[0]
    state = new_game(enemy=enemy)
    state.enemy_move_index = 1
    dazed = step(state, EndTurn())
    assert (dazed.player_hp, dazed.player_vulnerable) == (29, 0)
    assert "BGDazed" in dazed.hand
    assert dazed.cards["BGDazed"].playable is False
    dazed.enemy_move_index = 2
    vulnerable = step(dazed, EndTurn())
    assert (vulnerable.player_hp, vulnerable.player_vulnerable) == (28, 1)


def test_medium_spike_slime_vulnerable_move_acts_after_ally():
    enemy = make_spike_slime_medium("V2D")
    state = new_game(deck=(), enemies=(enemy,
                                     EnemyDefinition("slime_ally", 5, 2)))
    state.enemy_move_index = 0
    after = step(state, EndTurn())
    assert (after.player_hp, after.player_vulnerable) == (27, 1)


def test_medium_spike_slime_inherited_hp_and_poison_and_encoder():
    inherited = make_spike_slime_medium("2DV", hp=3, poison=2)
    state = new_game(enemy=inherited)
    assert (state.enemy_hp, state.enemy_poison) == (3, 2)
    tokens = mechanic_tokens(SPIKE_SLIME_MEDIUM_VARIANTS[0])
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.APPLY_VULNERABLE
               and token.resource == Resource.PLAYER_VULNERABLE
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 296 for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(inherited).shape == (16,)


def test_medium_spike_slime_lick_block_and_following_vulnerable_damage():
    state = new_game(deck=(), enemy=SPIKE_SLIME_MEDIUM_VARIANTS[0])
    state.enemy_move_index = 2
    state.block = 1
    licked = step(state, EndTurn())
    assert (licked.player_hp, licked.block, licked.player_vulnerable) == (30, 0, 1)
    licked.enemy_move_index = 0
    tackled = step(licked, EndTurn())
    assert tackled.player_hp == 26
