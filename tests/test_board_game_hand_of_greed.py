import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, HAND_OF_GREED


@pytest.mark.parametrize("card,bonus", ((HAND_OF_GREED, 3),
                                        (HAND_OF_GREED.upgraded(), 5)))
@pytest.mark.parametrize("gold,eligible", ((9, False), (10, True)))
def test_hand_of_greed_damage_uses_gold_without_spending_it(card, bonus, gold, eligible):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0,
                     player_gold=gold)
    state.hand = [card.key]
    played = step(state, PlayCard(0))
    assert played.enemy_hp == state.enemy_hp - 4 - (bonus if eligible else 0)
    assert played.player_gold == gold
    assert played.energy == state.energy - 2


def test_hand_of_greed_encoder_exposes_gold_threshold_and_bonus():
    for card, bonus in ((HAND_OF_GREED, 3), (HAND_OF_GREED.upgraded(), 5)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.DEAL_DAMAGE and
                   token.resource == Resource.PLAYER_GOLD and
                   token.min_player_gold == math.log1p(10) and
                   token.bonus_if_player_gold == math.log1p(bonus)
                   for token in tokens)


def test_hand_of_greed_bonus_is_normal_attack_damage_against_block():
    for gold, expected_hp_loss in ((9, 0), (10, 3)):
        state = new_game(deck=(), cards=CARDS, player_gold=gold)
        state.hand = [HAND_OF_GREED.key]
        state.player_strength = 1
        state.enemy_block = 5
        result = step(state, PlayCard(0))
        assert result.enemy_block == 0
        assert result.enemy_hp == state.enemy_hp - expected_hp_loss
        assert result.player_gold == gold
