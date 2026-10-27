import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, PlayCard, Resource, Target, Trigger, new_game,
                           step)
from spire_rl.game.content.board_game.enemies import ENEMIES, GREMLIN_NOB_VARIANTS
from spire_rl.game.content.board_game.enemies.gremlin_nob import make_gremlin_nob


@pytest.mark.parametrize("ascension,hp,opening_damage,second_strength", (
    (0, 14, 0, 0), (1, 17, 0, 1), (12, 19, 1, 1),
))
def test_gremlin_nob_bellows_then_repeats_strengthening_attacks(
        ascension, hp, opening_damage, second_strength):
    enemy = make_gremlin_nob(ascension)
    state = new_game(deck=(), enemy=enemy)
    assert (state.enemy_hp, state.enemy_attack, state.enemy_power_stacks) == (hp, opening_damage, {})
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_power_stacks, state.enemy_attack) == (
        30 - opening_damage, {"BGAnger": 1}, 3)
    state = step(state, EndTurn())
    assert (state.player_hp, state.enemy_strength, state.enemy_attack) == (
        27 - opening_damage, second_strength, 3 + second_strength)


def test_gremlin_nob_anger_reacts_to_skill_after_bellow():
    skill = CardDefinition("defend", 0, (
        Effect(EffectType.GAIN_BLOCK, 2, Target.SELF),
    ), card_kind=CardKind.SKILL)
    state = new_game(deck=(skill.key,), cards={skill.key: skill},
                     hand_size=1, enemy=make_gremlin_nob())
    state = step(state, EndTurn())
    state = step(state, PlayCard(state.hand.index(skill.key)))
    assert (state.player_hp, state.block) == (30, 1)


@pytest.mark.parametrize("ascension,health_after_three,strength", (
    (0, 24, 0), (1, 23, 2), (12, 22, 2),
))
def test_gremlin_nob_repeats_attacks_with_post_hit_strength(
        ascension, health_after_three, strength):
    state = new_game(deck=(), enemy=make_gremlin_nob(ascension))
    bellowed = step(state, EndTurn())
    first = step(bellowed, EndTurn())
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_strength) == (
        health_after_three, strength)
    assert first.enemy_attack == 3 + (1 if ascension else 0)


def test_gremlin_nob_opening_and_repeat_damage_use_block_before_hp():
    state = new_game(deck=(), enemy=make_gremlin_nob(12))
    state.block = 1
    opening = step(state, EndTurn())
    assert (opening.player_hp, opening.block) == (30, 0)
    opening.block = 3
    attack = step(opening, EndTurn())
    assert (attack.player_hp, attack.block, attack.enemy_strength) == (30, 0, 1)


def test_gremlin_nob_variants_encode_anger_and_attack_sequence():
    assert {enemy.key for enemy in GREMLIN_NOB_VARIANTS} == {
        "BGGremlinNob", "BGGremlinNob_a1", "BGGremlinNob_a12"}
    for enemy in GREMLIN_NOB_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        tokens = mechanic_tokens(enemy)
        assert any(token.trigger == Trigger.SKILL_CARD_PLAYED for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_PLAYERS for token in tokens)
        assert enemy.scripted_moves[1].effects[0].target == Target.ALL_PLAYERS
    assert GREMLIN_NOB_VARIANTS[0].scripted_moves[0].effects[0].target == Target.ENEMY
    assert GREMLIN_NOB_VARIANTS[2].scripted_moves[0].effects[1].target == Target.ALL_PLAYERS


def test_gremlin_nob_model_inputs_keep_attack_and_strength_quantities():
    tokens = mechanic_tokens(make_gremlin_nob(12))
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ALL_PLAYERS
               and token.resource == Resource.PLAYER_HP
               and token.amount == math.log1p(3) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_STRENGTH
               and token.amount == math.log1p(1) for token in tokens)


def test_gremlin_nob_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_gremlin_nob(21)
