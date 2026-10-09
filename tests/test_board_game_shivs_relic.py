from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (Effect, EffectType, PlayCard, Resource, Target, UseShiv,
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
    assert any(token.resource == Resource.SHIVS and token.amount for token in tokens)
    assert any(token.effect_type == EffectType.DEAL_DAMAGE and token.amount for token in tokens)
    assert SemanticEntityEncoder()(SHIVS).shape == (64,)
