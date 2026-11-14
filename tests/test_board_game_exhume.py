import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, ChooseExhaustCard, EffectType,
                           PlayCard, Resource, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, EXHUME


@pytest.mark.parametrize("card,cost", ((EXHUME, 1), (EXHUME.upgrade, 0)))
def test_exhume_recovers_one_exhausted_card_and_exhausts_itself(card, cost):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.SKILL
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key]
    state.exhaust_pile = ["BGStrike_R", EXHUME.key, "BGDefend_R"]
    pending = step(state, PlayCard(0))
    assert pending.energy == state.energy - cost
    assert pending.exhaust_pile == ["BGStrike_R", EXHUME.key,
                                    "BGDefend_R", card.key]
    assert legal_actions(pending) == (ChooseExhaustCard(0), ChooseExhaustCard(2))
    selected = step(pending, ChooseExhaustCard(2))
    assert selected.hand == ["BGDefend_R"]
    assert selected.exhaust_pile == ["BGStrike_R", EXHUME.key, card.key]
    assert not selected.pending_exhaust_choice


def test_exhume_with_no_other_eligible_exhaust_card_has_no_choice():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [EXHUME.key]
    state.exhaust_pile = [EXHUME.upgrade.key]
    after = step(state, PlayCard(0))
    assert after.exhaust_pile == [EXHUME.upgrade.key, EXHUME.key]
    assert after.hand == []
    assert not after.pending_exhaust_choice


def test_exhume_returns_sentinel_without_retriggering_its_exhaust_energy():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [EXHUME.key]
    state.exhaust_pile = ["BGSentinel"]

    recovered = step(state, PlayCard(0))
    assert recovered.hand == ["BGSentinel"]
    assert recovered.energy == state.energy - 1
    assert recovered.exhaust_pile == [EXHUME.key]
    assert not recovered.pending_exhaust_choice


def test_exhume_encoder_shares_exhaust_to_hand_transfer_and_exclusion():
    for card in (EXHUME, EXHUME.upgrade):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.RETURN_CHOSEN_EXHAUST_TO_HAND
                   and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)
        assert any(token.kind == 51 and token.resource == Resource.HAND_CARDS
                   for token in tokens)
        assert any(token.kind == 50 and token.resource == Resource.EXHAUST_PILE_CARDS
                   for token in tokens)
