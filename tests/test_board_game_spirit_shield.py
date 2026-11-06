import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, SPIRIT_SHIELD, STRIKE_RED


@pytest.mark.parametrize(("card", "exhausted"), (
    (SPIRIT_SHIELD, True),
    (SPIRIT_SHIELD.upgraded(), False),
))
def test_spirit_shield_gains_block_for_other_cards_and_upgrade_changes_exhaust(
        card, exhausted):
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [card.key, STRIKE_RED.key, STRIKE_RED.key]
    played = step(state, PlayCard(0))
    assert (played.block, played.energy) == (2, 1)
    assert (card.key in played.exhaust_pile) == exhausted
    assert (card.key in played.discard_pile) != exhausted
    assert any(token.effect_type == EffectType.GAIN_BLOCK_PER_CARD_IN_HAND
               and token.resource == Resource.HAND_CARDS
               for token in mechanic_tokens(card))


def test_spirit_shield_does_not_count_itself():
    state = new_game(deck=(SPIRIT_SHIELD.key,), cards=CARDS,
                     hand_size=1, enemy_attack=0)
    played = step(state, PlayCard(0))
    assert played.block == 0


def test_spirit_shield_applies_dexterity_to_each_block_grant():
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [SPIRIT_SHIELD.key, STRIKE_RED.key, STRIKE_RED.key]
    state.player_dexterity = 1
    played = step(state, PlayCard(0))
    assert played.block == 4


def test_spirit_shield_variants_are_registered():
    assert CARDS[SPIRIT_SHIELD.key] is SPIRIT_SHIELD
    assert CARDS[SPIRIT_SHIELD.upgraded().key] is SPIRIT_SHIELD.upgraded()
