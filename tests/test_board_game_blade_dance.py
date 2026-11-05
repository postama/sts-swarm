import pytest
from math import log1p

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (DiscardExcessShiv, EffectType, PlayCard, Resource,
                           UseShiv, legal_actions, new_game, step)
from spire_rl.game.content.board_game.cards import BLADE_DANCE, CARDS


@pytest.mark.parametrize("key,count", (("BGBladeDance", 2), ("BGBladeDance+", 3)))
def test_blade_dance_grants_usable_shivs(key, count):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [key]
    after = step(state, PlayCard(0))
    assert (after.energy, after.shivs, after.enemy_hp) == (state.energy - 1, count, 20)
    used = step(after, UseShiv())
    assert (used.shivs, used.enemy_hp) == (count - 1, 19)


def test_blade_dance_registered_and_encodes_shiv_resource():
    assert CARDS[BLADE_DANCE.key] is BLADE_DANCE
    assert CARDS[BLADE_DANCE.upgrade.key] is BLADE_DANCE.upgrade
    for card in (BLADE_DANCE, BLADE_DANCE.upgrade):
        assert any(token.effect_type == EffectType.GAIN_SHIV and
                   token.resource == Resource.SHIVS for token in mechanic_tokens(card))


def test_blade_dance_overflow_requires_shiv_use_or_discard():
    for card, gained in ((BLADE_DANCE, 2), (BLADE_DANCE.upgrade, 3)):
        state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
        state.hand = [card.key]
        state.shivs = 4
        pending = step(state, PlayCard(0))
        assert pending.shivs == 4 + gained
        assert legal_actions(pending) == (UseShiv(), DiscardExcessShiv())
        discarded = step(pending, DiscardExcessShiv())
        assert discarded.shivs == 3 + gained

        shiv = next(token for token in mechanic_tokens(card)
                    if token.kind == 5 and token.effect_type == EffectType.GAIN_SHIV)
        assert shiv.resource == Resource.SHIVS
        assert shiv.amount == log1p(gained)
