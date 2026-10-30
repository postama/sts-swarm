from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, SPHERIC_GUARDIAN


def test_spheric_guardian_keeps_starting_block_and_alternates_attacks():
    state = new_game(deck=(), enemy=SPHERIC_GUARDIAN)
    assert (state.enemy_hp, state.enemy_block, state.enemy_barricade,
            state.enemy_attack) == (5, 10, True, 2)
    expected = ((28, 15, 5), (23, 15, 2), (21, 20, 5))
    for hp, block, next_attack in expected:
        state = step(state, EndTurn())
        assert (state.player_hp, state.enemy_block, state.enemy_attack) == (
            hp, block, next_attack)


def test_spheric_guardian_starting_block_absorbs_damage_and_persists():
    strike = CardDefinition("test_strike", 0, (
        Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),
    ))
    state = new_game(deck=(strike.key,), cards={strike.key: strike},
                     hand_size=1, enemy=SPHERIC_GUARDIAN)
    state = step(state, PlayCard(0))
    assert (state.enemy_hp, state.enemy_block) == (5, 4)
    state = step(state, EndTurn())
    assert (state.enemy_hp, state.enemy_block) == (5, 9)


def test_spheric_guardian_retained_block_absorbs_damage_before_hp():
    first_hit = CardDefinition("spheric_first_hit", 0, (
        Effect(EffectType.DEAL_DAMAGE, 12, Target.ENEMY),
    ))
    second_hit = CardDefinition("spheric_second_hit", 0, (
        Effect(EffectType.DEAL_DAMAGE, 6, Target.ENEMY),
    ))
    state = new_game(deck=(), cards={first_hit.key: first_hit,
                                     second_hit.key: second_hit},
                     enemy=SPHERIC_GUARDIAN)
    state.hand = [first_hit.key]
    damaged = step(state, PlayCard(0))
    assert (damaged.enemy_block, damaged.enemy_hp) == (0, 3)
    guarded = step(damaged, EndTurn())
    assert (guarded.enemy_block, guarded.enemy_hp) == (5, 3)
    guarded.hand = [second_hit.key]
    damaged_again = step(guarded, PlayCard(0))
    assert (damaged_again.enemy_block, damaged_again.enemy_hp) == (0, 2)


def test_spheric_guardian_encoder_contains_barricade_block_and_loop():
    assert ENEMIES[SPHERIC_GUARDIAN.key] is SPHERIC_GUARDIAN
    tokens = mechanic_tokens(SPHERIC_GUARDIAN)
    assert any(token.effect_type == EffectType.GAIN_BARRICADE
               and token.target == Target.ENEMY for token in tokens)
    assert sum(token.effect_type == EffectType.GAIN_BLOCK for token in tokens) == 2
    assert any(token.kind == 34 for token in tokens)
