import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import (CARDS, PROTECT,
                                                     SANDS_OF_TIME,
                                                     STRIKE_WATCHER)


@pytest.mark.parametrize(("card", "other_hand", "damage"), (
    (SANDS_OF_TIME, [], 3),
    (SANDS_OF_TIME, [STRIKE_WATCHER.key], 3),
    (SANDS_OF_TIME, [PROTECT.key], 5),
    (SANDS_OF_TIME, [PROTECT.key, PROTECT.key], 7),
    (SANDS_OF_TIME.upgraded(), [PROTECT.key], 6),
    (SANDS_OF_TIME.upgraded(), [PROTECT.key, PROTECT.key], 9),
))
def test_sands_of_time_scales_with_other_retain_cards(card, other_hand, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=12, enemy_attack=0)
    state.hand = [card.key, *other_hand]
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.energy) == (12 - damage, 1)


def test_sands_of_time_bonus_combines_with_wrath_before_block():
    state = new_game(deck=(), cards=CARDS, enemy_hp=12, enemy_attack=0)
    state.hand = [SANDS_OF_TIME.key, PROTECT.key]
    state.stance = Stance.WRATH
    state.enemy_block = 2
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block) == (8, 0)


def test_sands_of_time_variants_encode_retain_scaling():
    for card, bonus in ((SANDS_OF_TIME, 2),
                        (SANDS_OF_TIME.upgraded(), 3)):
        assert CARDS[card.key] is card
        assert card.retain
        tokens = mechanic_tokens(card)
        assert any(token.kind == 82 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.resource == Resource.HAND_CARDS
                   and token.amount == pytest.approx(math.log1p(bonus))
                   for token in tokens)
