import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardExcessShiv, Effect, EffectType, EndTurn,
                           EnemyDefinition, Target,
                           UseShiv, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.engine import IllegalAction, _resolve


def test_shiv_tokens_are_attack_actions_and_survive_end_turn():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 2, Target.SELF))
    state.player_strength = 1
    state.enemy_block = 1
    state.enemy_vulnerable = 1
    first = step(state, UseShiv())
    assert (first.shivs, first.enemy_hp, first.enemy_block, first.enemy_vulnerable) == (1, 17, 0, 0)
    assert (first.attacks_played_this_turn, first.cards_played_this_turn) == (1, 0)
    assert state.shivs == 2
    second = step(first, EndTurn())
    assert second.shivs == 1
    assert UseShiv() in legal_actions(second)


def test_shiv_overflow_requires_use_or_discard_until_five():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 7, Target.SELF))
    assert legal_actions(state) == (UseShiv(), DiscardExcessShiv())
    with pytest.raises(IllegalAction):
        step(state, EndTurn())
    discarded = step(state, DiscardExcessShiv())
    assert (discarded.shivs, discarded.enemy_hp) == (6, 20)
    used = step(discarded, UseShiv())
    assert (used.shivs, used.enemy_hp) == (5, 19)
    assert DiscardExcessShiv() not in legal_actions(used)


def test_shiv_damage_bonus_affects_shivs_only_and_is_encoded_as_shiv_resource():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 1, Target.SELF))
    _resolve(state, Effect(EffectType.GAIN_SHIV_DAMAGE_BONUS, 2, Target.SELF))
    result = step(state, UseShiv())
    assert (result.enemy_hp, result.shiv_damage_bonus) == (17, 2)
    tokens = mechanic_tokens(CARDS["BGShivSurrogate"])
    assert any(token.effect_type == EffectType.DEAL_DAMAGE for token in tokens)


def test_shivs_clear_after_victory():
    state = new_game(deck=(), cards=CARDS, enemy_hp=1, enemy_attack=0)
    _resolve(state, Effect(EffectType.GAIN_SHIV, 2, Target.SELF))
    result = step(state, UseShiv())
    assert result.winner == "player"
    assert result.shivs == 0


def test_shiv_target_choice_applies_to_selected_living_enemy_during_overflow():
    state = new_game(deck=(), cards=CARDS,
                     enemies=(EnemyDefinition("front", 4, 0),
                              EnemyDefinition("rear", 4, 0)))
    _resolve(state, Effect(EffectType.GAIN_SHIV, 6, Target.SELF))
    assert legal_actions(state) == (UseShiv(0), UseShiv(1), DiscardExcessShiv())
    used = step(state, UseShiv(1))
    assert used.shivs == 5
    assert used.enemy_hp == 4
    assert used.enemy_members[1].hp == 3

    used.enemy_members[1].hp = 0
    assert UseShiv(1) not in legal_actions(used)
    with pytest.raises(IllegalAction):
        step(used, UseShiv(1))
