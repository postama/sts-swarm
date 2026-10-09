import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import CardDefinition, Effect, EffectType, Target, new_game
from spire_rl.game.content.board_game.cards.shiv_surrogate import CARD as SHIV
from spire_rl.game.engine import _resolve


def test_virtual_attacks_share_attack_damage_but_do_not_spend_shivs_or_accuracy():
    state = new_game(deck=(), enemy_hp=20, enemy_attack=0)
    state.shivs = 2
    state.shiv_damage_bonus = 2
    state.player_weak = 1
    state.enemy_vulnerable = 1
    effect = Effect(EffectType.PLAY_VIRTUAL_ATTACK, 3, Target.ENEMY, card=SHIV)
    _resolve(state, effect)
    assert (state.enemy_hp, state.shivs, state.shiv_damage_bonus) == (17, 2, 2)
    assert (state.player_weak, state.enemy_vulnerable) == (0, 0)
    assert (state.attacks_played_this_turn, state.cards_played_this_turn) == (3, 0)


def test_virtual_attack_requires_attack_card_and_encodes_its_damage():
    non_attack = CardDefinition("not_attack", 0, ())
    with pytest.raises(ValueError):
        Effect(EffectType.PLAY_VIRTUAL_ATTACK, 1, Target.ENEMY, card=non_attack)
    effect = Effect(EffectType.PLAY_VIRTUAL_ATTACK, 2, Target.ENEMY, card=SHIV)
    card = CardDefinition("virtual_attack_source", 0, (effect,))
    types = [token.effect_type for token in mechanic_tokens(card) if token.effect_type]
    assert EffectType.PLAY_VIRTUAL_ATTACK in types
    assert EffectType.DEAL_DAMAGE in types
