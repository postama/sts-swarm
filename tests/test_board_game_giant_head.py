"""Giant Head counts down, then repeats stronger attacks under Slow."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EndTurn, PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.enemies import ENEMIES, GIANT_HEAD_VARIANTS
from spire_rl.game.content.board_game.enemies.giant_head import make_giant_head
from spire_rl.game.content.board_game.powers import SLOW


@pytest.mark.parametrize("ascension,hp,second_hit,smash", (
    (0, 80, 0, 7), (1, 85, 5, 8), (12, 90, 6, 9),
))
def test_giant_head_countdown_and_repeated_strength_attacks(
        ascension, hp, second_hit, smash):
    state = new_game(deck=(), enemy=make_giant_head(ascension), player_hp=40)
    assert state.enemy_hp == hp
    assert state.enemy_power_stacks[SLOW.key] == 1
    assert state.enemy_attack == 0
    first = step(state, EndTurn())
    assert (first.player_hp, first.enemy_attack) == (40, second_hit)
    second = step(first, EndTurn())
    assert (second.player_hp, second.enemy_attack) == (40 - second_hit, 0)
    third = step(second, EndTurn())
    assert (third.player_hp, third.enemy_attack) == (40 - second_hit, smash)
    fourth = step(third, EndTurn())
    assert fourth.player_hp == 40 - second_hit - smash
    assert (fourth.enemy_strength, fourth.enemy_attack) == (1, smash + 1)
    fifth = step(fourth, EndTurn())
    assert fifth.player_hp == 40 - second_hit - smash - (smash + 1)
    assert fifth.enemy_strength == 2


def test_giant_head_slow_adds_one_damage_before_enemy_block():
    attack = CardDefinition("giant_head_test_attack", 0, (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),),
        card_kind=CardKind.ATTACK)
    state = new_game(deck=(), cards={attack.key: attack}, enemy=GIANT_HEAD_VARIANTS[0])
    state.hand = [attack.key]
    state.enemy_block = 1
    played = step(state, PlayCard(0))
    assert played.enemy_block == 0
    assert played.enemy_hp == 79


def test_giant_head_variants_encode_countdown_slow_and_strength():
    assert {enemy.key for enemy in GIANT_HEAD_VARIANTS} == {
        "BGGiantHead", "BGGiantHead_a1", "BGGiantHead_a12"}
    for enemy in GIANT_HEAD_VARIANTS:
        assert ENEMIES[enemy.key] is enemy
        assert all(effect.target == Target.ALL_PLAYERS
                   for move in enemy.scripted_moves for effect in move.effects
                   if effect.type == EffectType.DEAL_DAMAGE)
        tokens = mechanic_tokens(enemy)
        assert sum(token.kind == 22 for token in tokens) == 4
        assert any(token.kind == 34 for token in tokens)
        assert any(token.kind == 106 for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_STRENGTH
                   and token.target == Target.ENEMY for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE
                   and token.target == Target.ALL_PLAYERS for token in tokens)


def test_giant_head_rejects_invalid_ascension():
    with pytest.raises(ValueError, match="ascension"):
        make_giant_head(-1)
