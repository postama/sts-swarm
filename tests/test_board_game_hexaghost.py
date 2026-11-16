import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, Target, new_game, step
from spire_rl.game.content.board_game.enemies import ENEMIES, HEXAGHOST_VARIANTS
from spire_rl.game.content.board_game.enemies.hexaghost import make_hexaghost


@pytest.mark.parametrize("ascension,hp,burn_counts,attacks", (
    (0, 36, (1, 2, 4, 4, 5, 7), (1, 4, 0, 3, 2, 6, 2)),
    (10, 38, (2, 3, 5, 5, 6, 8), (1, 4, 0, 4, 3, 6, 2)),
))
def test_hexaghost_completes_cycle_and_restarts_with_strength(
    ascension, hp, burn_counts, attacks
):
    state = new_game(deck=(), enemy=make_hexaghost(ascension), player_hp=100,
                     hand_size=1)
    assert (state.enemy_hp, state.enemy_attack) == (hp, attacks[0])
    for turn, (burn_count, next_attack) in enumerate(zip(burn_counts, attacks[1:]), 1):
        state = step(state, EndTurn())
        assert (state.hand.count("BGBurn") + state.draw_pile.count("BGBurn")
                + state.discard_pile.count("BGBurn")) == burn_count
        assert state.enemy_attack == next_attack
        if turn == 4:
            assert state.enemy_block == 5
        if turn == 6:
            assert state.enemy_strength == 1


def test_hexaghost_burn_and_two_vulnerable_hits_resolve_separately():
    state = new_game(deck=(), enemy=make_hexaghost(), player_hp=30)
    after_sear = step(state, EndTurn())
    assert after_sear.player_hp == 29
    assert after_sear.hand == ["BGBurn"]
    after_sear.player_vulnerable = 1
    after_flame_charge = step(after_sear, EndTurn())
    # Burn loses 1 HP; Vulnerable adds 1 to each of the two 2-damage hits.
    assert after_flame_charge.player_hp == 22
    assert after_flame_charge.enemy_strength == 0


def test_hexaghost_variants_are_registered_with_burn_block_strength_and_loop():
    assert {enemy.key for enemy in HEXAGHOST_VARIANTS} == {"BGHexaghost", "BGHexaghost_a10"}
    for enemy in HEXAGHOST_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 22 for token in tokens) == 6
        assert any(token.kind == 34 for token in tokens)
        assert any(token.effect_type == EffectType.ADD_TO_DISCARD
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert all(effect.target == Target.ALL_PLAYERS
                   for move in enemy.scripted_moves for effect in move.effects
                   if effect.type in (EffectType.DEAL_DAMAGE,
                                      EffectType.ADD_TO_DISCARD))
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ENEMY for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.ENEMY for token in tokens)


def test_hexaghost_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_hexaghost(21)
