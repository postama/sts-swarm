import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD as SHIV


BARRAGE = CardDefinition("test_shiv_barrage", 1, (
    Effect(EffectType.DEAL_DAMAGE, 1, Target.ENEMY),
    Effect(EffectType.THROW_ALL_SHIVS, 1, Target.ENEMY, card=SHIV),
), card_kind=CardKind.ATTACK)


def _state():
    state = new_game(deck=(), cards={BARRAGE.key: BARRAGE},
                     enemy_hp=20, enemy_attack=0)
    state.hand = [BARRAGE.key]
    state.shivs = 2
    return state


def test_barrage_spends_each_shiv_after_initial_attack_consumes_vulnerable():
    state = _state()
    state.enemy_vulnerable = 1
    state.shiv_damage_bonus = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.shivs, result.enemy_vulnerable) == (12, 0, 0)
    assert (result.attacks_played_this_turn, result.cards_played_this_turn) == (3, 1)


def test_barrage_consumes_weak_with_initial_attack_before_shivs():
    state = _state()
    state.player_weak = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.player_weak, result.shivs) == (16, 0, 0)


def test_barrage_stops_if_initial_attack_defeats_enemy():
    state = _state()
    state.enemy_hp = 1
    result = step(state, PlayCard(0))
    assert (result.enemy_hp, result.attacks_played_this_turn) == (0, 1)


def test_barrage_encodes_spent_shivs_and_attack_damage():
    tokens = mechanic_tokens(BARRAGE)
    assert any(token.effect_type == EffectType.THROW_ALL_SHIVS and
               token.resource == Resource.SHIVS for token in tokens)
    assert sum(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens) == 2
    with pytest.raises(ValueError, match="Shiv barrage"):
        Effect(EffectType.THROW_ALL_SHIVS, 1, Target.SELF, card=SHIV)
