import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Target, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.the_bomb import CARD, UPGRADED


@pytest.mark.parametrize("card,damage", ((CARD, 10), (UPGRADED, 12)))
def test_the_bomb_deals_delayed_damage_and_exhausts(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=30, enemy_attack=0)
    state.hand = [card.key]
    state = step(state, PlayCard(0))
    assert state.energy == 1
    assert state.active_powers == [card.key]
    for remaining in (2, 1):
        state = step(state, EndTurn())
        assert state.enemy_hp == 30
        assert state.timed_power_instances[0][1] == remaining
    state = step(state, EndTurn())
    assert state.enemy_hp == 30 - damage
    assert state.exhaust_pile == [card.key]
    assert state.active_powers == []


def test_the_bomb_upgrade_encodes_duration_timing_and_damage():
    assert CARD.upgrade is UPGRADED
    for card in (CARD, UPGRADED):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_TIMED_POWER
                   and token.target == Target.SELF
                   and token.resource == Resource.TURN_NUMBER
                   and token.amount == math.log1p(3) for token in tokens)
        assert any(token.kind == 111 and token.trigger == Trigger.END_TURN_BEFORE_CARDS
                   for token in tokens)
