import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, FLAME_BARRIER
from spire_rl.game.definitions import DamageKind, ScriptedEnemyMove


ENEMY = EnemyDefinition("two-hit-intent", 10, 0, scripted_moves=(
    ScriptedEnemyMove("double", (
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
        Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),
    )),
))


@pytest.mark.parametrize("card,block", ((FLAME_BARRIER, 3), (FLAME_BARRIER.upgrade, 4)))
def test_flame_barrier_blocks_and_hits_per_declared_enemy_attack(card, block):
    state = new_game(deck=(), cards=CARDS, enemy=ENEMY)
    state.hand = [card.key]
    state.player_dexterity = 1
    after = step(state, PlayCard(0))
    assert (after.energy, after.block, after.enemy_hp) == (state.energy - 2,
                                                          block + 1, 8)
    assert after.player_hp == state.player_hp


def test_flame_barrier_registered_and_encodes_intent_hits_as_skill():
    assert CARDS[FLAME_BARRIER.key] is FLAME_BARRIER
    assert CARDS[FLAME_BARRIER.upgrade.key] is FLAME_BARRIER.upgrade
    for card, block in ((FLAME_BARRIER, 3), (FLAME_BARRIER.upgrade, 4)):
        assert card.kind == CardKind.SKILL
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_BLOCK and
                   token.amount == math.log1p(block) for token in tokens)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE_PER_ENEMY_INTENDED_HIT and
                   token.resource == Resource.ENEMY_INTENDED_HITS and
                   token.damage_kind == DamageKind.THORNS for token in tokens)


def test_source_flame_barrier_resolves_each_hit_through_block_and_skips_nonattackers():
    defending_enemy = EnemyDefinition("defending-intent", 10, 0, scripted_moves=(
        ScriptedEnemyMove("defend", (Effect(EffectType.GAIN_BLOCK, 2, Target.ENEMY),)),
    ))
    state = new_game(deck=(), cards=CARDS, enemies=(ENEMY, defending_enemy))
    state.hand = [FLAME_BARRIER.key]
    state.enemy_block = 1
    after = step(state, PlayCard(0))
    assert (after.enemy_hp, after.enemy_block) == (9, 0)
    assert after.enemy_members[1].hp == 10
    assert after.block == 3
