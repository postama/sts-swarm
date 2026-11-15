import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, TALK_TO_THE_HAND


@pytest.mark.parametrize(("card", "miracles", "damage"), (
    (TALK_TO_THE_HAND, 0, 2),
    (TALK_TO_THE_HAND, 3, 2),
    (TALK_TO_THE_HAND.upgraded(), 3, 3),
))
def test_talk_to_the_hand_gains_block_per_miracle_after_damage(card, miracles, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.miracles = miracles
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block, played.miracles) == (
        20 - damage, miracles, miracles)


def test_talk_to_the_hand_counts_miracles_after_cost_payment():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [TALK_TO_THE_HAND.key]
    state.energy = 0
    state.miracles = 3
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block, played.miracles) == (18, 2, 2)


def test_talk_to_the_hand_applies_dexterity_to_each_miracle_block_gain():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [TALK_TO_THE_HAND.key]
    state.miracles = 2
    state.player_dexterity = 1
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block) == (18, 4)


def test_talk_to_the_hand_encoder_exposes_damage_then_block_repeats():
    for card, damage in ((TALK_TO_THE_HAND, 2), (TALK_TO_THE_HAND.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        damage_index = next(index for index, token in enumerate(tokens)
                            if token.effect_type == EffectType.DEAL_DAMAGE
                            and token.amount == pytest.approx(math.log1p(damage)))
        block_index = next(index for index, token in enumerate(tokens)
                           if token.effect_type == EffectType.GAIN_BLOCK_PER_RESOURCE)
        assert damage_index < block_index
        assert any(token.kind == 86 and token.resource == Resource.MIRACLES
                   and token.effect_type == EffectType.GAIN_BLOCK for token in tokens)
