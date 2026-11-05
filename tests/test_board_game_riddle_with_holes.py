from math import log1p

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardKind, DiscardExcessShiv, EffectType, PlayCard,
                           Resource, UseShiv, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, RIDDLE_WITH_HOLES
from spire_rl.game.content.board_game.relics import SHIVS


@pytest.mark.parametrize("key,count", (("BGRiddleWithHoles", 4),
                                      ("BGRiddleWithHoles+", 5)))
def test_riddle_with_holes_gains_shivs_as_a_skill(key, count):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [key]
    after = step(state, PlayCard(0))
    assert (after.energy, after.shivs, after.relics) == (state.energy - 2, count, (SHIVS,))
    assert UseShiv() in legal_actions(after)
    assert CARDS[key].kind == CardKind.SKILL


def test_riddle_with_holes_overflow_uses_shared_cap_choice():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = ["BGRiddleWithHoles", "BGBladeDance"]
    after = step(step(state, PlayCard(0)), PlayCard(0))
    assert (after.shivs, legal_actions(after)) == (
        6, (UseShiv(), DiscardExcessShiv()))


def test_riddle_with_holes_registered_and_encodes_shivs():
    assert CARDS[RIDDLE_WITH_HOLES.key] is RIDDLE_WITH_HOLES
    assert CARDS[RIDDLE_WITH_HOLES.upgrade.key] is RIDDLE_WITH_HOLES.upgrade
    for card, count in ((RIDDLE_WITH_HOLES, 4),
                        (RIDDLE_WITH_HOLES.upgrade, 5)):
        assert any(token.effect_type == EffectType.GAIN_SHIV and
                   token.resource == Resource.SHIVS and
                   token.amount == log1p(count) for token in mechanic_tokens(card))


def test_upgraded_riddle_with_holes_overflow_grants_all_five_before_choice():
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.shivs = 1
    state.hand = [RIDDLE_WITH_HOLES.upgrade.key]
    after = step(state, PlayCard(0))
    assert after.shivs == 6
    assert legal_actions(after) == (UseShiv(), DiscardExcessShiv())
    discarded = step(after, DiscardExcessShiv())
    assert discarded.shivs == 5
