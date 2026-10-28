import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import RAGE, STRIKE_RED
from spire_rl.game.content.board_game.cards.rage import UPGRADED


def test_rage_grants_one_block_per_attack_remaining_in_hand():
    cards = {card.key: card for card in (RAGE, STRIKE_RED)}
    state = new_game(deck=(RAGE.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(RAGE.key)))
    assert (result.block, result.energy) == (2, 2)


def test_upgraded_rage_costs_zero():
    assert RAGE.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_RED)}
    state = new_game(deck=(UPGRADED.key, STRIKE_RED.key), cards=cards, hand_size=2)
    result = step(state, PlayCard(state.hand.index(UPGRADED.key)))
    assert (result.block, result.energy) == (1, 3)


def test_source_rage_grants_dexterity_modified_block_per_attack():
    cards = {card.key: card for card in (RAGE, STRIKE_RED)}
    state = new_game(deck=(RAGE.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    state.player_dexterity = 1
    result = step(state, PlayCard(state.hand.index(RAGE.key)))
    assert (result.block, result.energy) == (4, 2)

    for card in (RAGE, UPGRADED):
        assert any(token.kind == 5
                   and token.effect_type == EffectType.GAIN_BLOCK_PER_ATTACK_IN_HAND
                   and token.target == Target.SELF
                   and token.resource == Resource.HAND_ATTACK_CARDS
                   and token.amount == math.log1p(1)
                   for token in mechanic_tokens(card))
