import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, Effect, EffectType, EnemyDefinition,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DARK_SHACKLES
from spire_rl.game.definitions import ScriptedEnemyMove


@pytest.mark.parametrize("card,expected", ((DARK_SHACKLES, 2),
                                            (DARK_SHACKLES.upgrade, 3)))
@pytest.mark.parametrize("attacking", (False, True))
def test_dark_shackles_grants_block_only_for_attacking_enemy(card, expected, attacking):
    move = (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER) if attacking
            else Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY))
    enemy = EnemyDefinition("intent", 10, 0, scripted_moves=(
        ScriptedEnemyMove("move", (move,)),
    ))
    state = new_game(deck=(), cards=CARDS, enemy=enemy)
    state.hand = [card.key]
    after = step(state, PlayCard(0))
    assert after.block == (expected if attacking else 0)
    assert after.energy == state.energy
    assert after.exhaust_pile == [card.key]


def test_dark_shackles_registered_and_encodes_attacking_enemy_count():
    assert CARDS[DARK_SHACKLES.key] is DARK_SHACKLES
    assert CARDS[DARK_SHACKLES.upgrade.key] is DARK_SHACKLES.upgrade
    for card, amount in ((DARK_SHACKLES, 2), (DARK_SHACKLES.upgrade, 3)):
        assert card.kind == CardKind.SKILL
        token = next(token for token in mechanic_tokens(card) if token.effect_type)
        assert token.effect_type == EffectType.GAIN_BLOCK_PER_ATTACKING_ENEMY
        assert token.resource == Resource.ENEMIES_ATTACKING
        assert token.amount == math.log1p(amount)


def test_dark_shackles_counts_each_living_attacker_once():
    attacker = EnemyDefinition("attacker", 10, 0, scripted_moves=(
        ScriptedEnemyMove("attack", (Effect(EffectType.DEAL_DAMAGE, 1, Target.PLAYER),)),
    ))
    defender = EnemyDefinition("defender", 10, 0, scripted_moves=(
        ScriptedEnemyMove("defend", (Effect(EffectType.GAIN_BLOCK, 1, Target.ENEMY),)),
    ))
    state = new_game(deck=(), cards=CARDS,
                     enemies=(attacker, defender, attacker))
    state.hand = [DARK_SHACKLES.key]
    result = step(state, PlayCard(0))
    assert result.block == 4
