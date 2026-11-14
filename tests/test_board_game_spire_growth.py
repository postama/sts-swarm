from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, SPIRE_GROWTH


def test_spire_growth_opens_idle_then_uses_die_controlled_multihit_moves():
    state = new_game(deck=(), enemy=SPIRE_GROWTH)
    assert (state.enemy_hp, state.enemy_attack) == (28, 0)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_turns_taken) == (30, 1)
    assert state.enemy_attack in (5, 6)

    quick = state.clone()
    quick.enemy_move_index = 0
    quick.block = 2
    quick = step(quick, EndTurn())
    assert (quick.player_hp, quick.block) == (27, 0)

    smash = state.clone()
    smash.enemy_move_index = 1
    smash.block = 2
    smash = step(smash, EndTurn())
    assert (smash.player_hp, smash.block) == (26, 0)


def test_spire_growth_encoder_preserves_opening_die_faces_and_hit_order():
    assert ENEMIES[SPIRE_GROWTH.key] is SPIRE_GROWTH
    tokens = mechanic_tokens(SPIRE_GROWTH)
    assert any(token.kind == 22 for token in tokens)
    assert any(token.kind == 35 for token in tokens)
    assert sum(token.kind == 14 for token in tokens) == 6
    hits = [token.amount for token in tokens
            if token.effect_type == EffectType.DEAL_DAMAGE]
    assert len(hits) == 4 and hits[0] < hits[1] and hits[2] > hits[3]
    assert [[effect.target for effect in move.effects]
            for move in SPIRE_GROWTH.moves] == [
                [Target.PLAYER, Target.ALL_PLAYERS],
                [Target.PLAYER, Target.ALL_PLAYERS],
            ]
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS for token in tokens) == 2


def test_spire_growth_die_roll_selects_both_hits_with_vulnerable_and_block():
    for seed, roll, move_index, expected_hp in ((0, 3, 0, 25),
                                                (1, 5, 1, 22)):
        state = new_game(seed=seed, deck=(), enemy=SPIRE_GROWTH)
        after_opening = step(state, EndTurn())
        assert (after_opening.enemy_roll, after_opening.enemy_move_index) == (
            roll, move_index)
        after_opening.player_vulnerable = 1
        after_opening.block = 2

        after_attack = step(after_opening, EndTurn())
        assert (after_attack.player_hp, after_attack.block) == (expected_hp, 0)
        assert after_attack.player_vulnerable == 0
