import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (ChooseEnemyTarget, ChooseScryDiscards, Effect,
                           EffectType, EnemyDefinition, PlayCard, Target,
                           PotionDefinition, Trigger, UsePotion, legal_actions,
                           new_game, step)
from spire_rl.game.content.board_game.cards import (CARDS, CUT_THROUGH_FATE,
                                                     INJURY, THIRD_EYE, WEAVE)
from spire_rl.game.content.board_game.powers import CONCLUSION, TIME_WARP
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize(("card", "normal_damage", "scry_damage"), (
    (WEAVE, 1, 6), (WEAVE.upgraded(), 2, 8),
))
def test_weave_normal_play_and_scry_autoplay(card, normal_damage, scry_damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [card.key]
    normal = step(state, PlayCard(0))
    assert normal.enemy_hp == 30 - normal_damage

    state.hand = [THIRD_EYE.key]
    state.draw_pile = [card.key]
    pending = step(state, PlayCard(0))
    played = step(pending, ChooseScryDiscards((0,)))
    assert played.enemy_hp == 30 - scry_damage
    assert played.discard_pile.count(card.key) == 1
    assert played.attacks_played_this_turn == 1


def test_weave_scry_trigger_and_damage_bonus_are_model_inputs():
    for card, bonus in ((WEAVE, 5), (WEAVE.upgraded(), 6)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.trigger == Trigger.SCRY_DISCARD for token in tokens)
        assert any(token.effect_type == EffectType.PLAY_SCRIED_CARD
                   and token.amount == pytest.approx(math.log1p(bonus))
                   for token in tokens)


def test_scry_autoplayed_weave_chooses_enemy_before_following_draw():
    state = new_game(deck=(), cards=CARDS, enemies=(
        EnemyDefinition("first", 12, 0), EnemyDefinition("second", 12, 0)))
    state.hand = [CUT_THROUGH_FATE.key]
    state.draw_pile = [INJURY.key, WEAVE.key]
    pending = step(state, PlayCard(0, enemy_index=0))
    choosing = step(pending, ChooseScryDiscards((0,)))
    assert legal_actions(choosing) == (ChooseEnemyTarget(0), ChooseEnemyTarget(1))
    assert choosing.hand == []
    targeted = step(choosing, ChooseEnemyTarget(1))
    assert [enemy.hp for enemy in targeted.enemy_members] == [11, 6]
    assert targeted.hand == [INJURY.key]
    assert targeted.discard_pile.count(WEAVE.key) == 1


@pytest.mark.parametrize(("budget", "expected_hp", "expected_plays"), (
    (1, 30, 1), (2, 24, 2),
))
def test_scry_discarded_weave_respects_time_warp_play_limit(
        budget, expected_hp, expected_plays):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [THIRD_EYE.key]
    state.draw_pile = [WEAVE.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, budget, Target.PLAYER,
                           power=TIME_WARP))
    pending = step(state, PlayCard(0))
    assert pending.power_stacks[TIME_WARP.key] == budget - 1
    result = step(pending, ChooseScryDiscards((0,)))
    assert result.enemy_hp == expected_hp
    assert result.cards_played_this_turn == expected_plays
    assert result.discard_pile.count(WEAVE.key) == 1


def test_scry_discarded_weave_respects_generic_no_play_power():
    scry = PotionDefinition("test-scry", (
        Effect(EffectType.SCRY, 1, Target.SELF),))
    state = new_game(deck=(), cards=CARDS, potions=(scry,),
                     enemy_hp=30, enemy_attack=0)
    state.draw_pile = [WEAVE.key]
    _resolve(state, Effect(EffectType.APPLY_POWER, 1, Target.SELF,
                           power=CONCLUSION))
    pending = step(state, UsePotion(0))
    result = step(pending, ChooseScryDiscards((0,)))
    assert result.enemy_hp == 30
    assert result.cards_played_this_turn == 0
    assert result.discard_pile.count(WEAVE.key) == 1
