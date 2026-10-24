import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, PlayCard, Target, Trigger, new_game, step)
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


def test_gremlin_nob_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_gremlin_nob(21)
