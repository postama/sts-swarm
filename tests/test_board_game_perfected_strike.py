import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Resource, Target, new_game, step
from spire_rl.game.content.board_game.cards import (
    PERFECTED_STRIKE, STRIKE_BLUE, STRIKE_GREEN, STRIKE_RED, STRIKE_WATCHER,
)
from spire_rl.game.content.board_game.cards.perfected_strike import UPGRADED


def test_perfected_strike_counts_other_strikes_in_hand():
    cards = {card.key: card for card in (PERFECTED_STRIKE, STRIKE_RED)}
    state = new_game(deck=(PERFECTED_STRIKE.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(PERFECTED_STRIKE.key)))
    assert (result.enemy_hp, result.energy) == (25, 1)


def test_upgraded_perfected_strike_gains_two_per_strike():
    assert PERFECTED_STRIKE.upgraded() is UPGRADED
    cards = {card.key: card for card in (UPGRADED, STRIKE_RED)}
    state = new_game(deck=(UPGRADED.key, STRIKE_RED.key, STRIKE_RED.key),
                     cards=cards, hand_size=3)
    result = step(state, PlayCard(state.hand.index(UPGRADED.key)))
    assert result.enemy_hp == 23


def test_perfected_strike_counts_strikes_from_every_character():
    strikes = (STRIKE_RED, STRIKE_BLUE, STRIKE_GREEN, STRIKE_WATCHER)
    for card, expected_hp in ((PERFECTED_STRIKE, 23), (UPGRADED, 19)):
        cards = {entry.key: entry for entry in (card, *strikes)}
        state = new_game(deck=tuple(cards), cards=cards, hand_size=5)
        played = step(state, PlayCard(state.hand.index(card.key)))
        assert played.enemy_hp == expected_hp


def test_perfected_strike_encodes_hand_scaling_and_strike_tag():
    for card, per_strike in ((PERFECTED_STRIKE, 1), (UPGRADED, 2)):
        tokens = mechanic_tokens(card)
        damage = next(token for token in tokens if token.effect_type)
        assert damage.effect_type == EffectType.DEAL_DAMAGE
        assert damage.target == Target.ENEMY
        assert damage.resource == Resource.ENEMY_HP
        assert damage.bonus_per_strike_in_hand == math.log1p(per_strike)
        assert any(token.kind == 15 for token in tokens)
