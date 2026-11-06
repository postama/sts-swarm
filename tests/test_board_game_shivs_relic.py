from math import log1p

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, EnemyDefinition, PlayCard, Resource,
                           Target, UseShiv,
                           legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import RELICS, SHIVS
from spire_rl.game.engine import _resolve


def test_gaining_shivs_obtains_relic_once_and_uses_its_tokens():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = ["BGBladeDance", "BGCloakAndDagger"]
    first = step(state, PlayCard(0))
    assert (first.shivs, first.relics, first.relic_uses) == (2, (SHIVS,), [0])
    second = step(first, PlayCard(0))
    assert (second.shivs, second.relics, second.relic_uses) == (3, (SHIVS,), [0])
    used = step(second, UseShiv())
    assert (used.shivs, used.enemy_hp) == (2, 19)
    assert state.relics == ()


def test_shiv_relic_can_be_equipped_before_tokens_arrive():
    state = new_game(deck=(), cards=CARDS, relics=(SHIVS,), enemy_attack=0)
    assert state.shivs == 0
    assert UseShiv() not in legal_actions(state)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 1, Target.SELF))
    assert state.relics == (SHIVS,)
    assert state.shivs == 1


def test_shiv_relic_registered_and_encodes_resource_attack():
    assert RELICS[SHIVS.key] is SHIVS
    tokens = mechanic_tokens(SHIVS)
    assert any(token.kind == 37 and token.resource == Resource.SHIVS
               and token.amount == log1p(5) for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE
               and token.target == Target.ENEMY
               and token.resource == Resource.ENEMY_HP
               and token.amount == log1p(1) for token in tokens)
    assert SemanticEntityEncoder()(SHIVS).shape == (64,)


def test_spent_shiv_hits_chosen_enemy_and_block_before_hp():
    state = new_game(deck=(), cards=CARDS, relics=(SHIVS,),
                     enemies=(EnemyDefinition("first", 8, 0),
                              EnemyDefinition("second", 8, 0)))
    state.shivs = 1
    state.shiv_damage_bonus = 1
    state.enemy_members[1].block = 1
    assert UseShiv(1) in legal_actions(state)
    used = step(state, UseShiv(1))
    assert used.shivs == 0
    assert used.enemy_hp == 8
    assert used.enemy_members[1].hp == 7
    assert used.enemy_members[1].block == 0
