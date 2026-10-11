import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, DEVOTION, STRIKE_WATCHER
from spire_rl.game.content.board_game.powers import DEVOTION as DEVOTION_POWER


@pytest.mark.parametrize(("card", "duration"), (
    (DEVOTION, 3), (DEVOTION.upgraded(), 4),
))
def test_devotion_triggers_each_turn_then_exhausts_exact_card(card, duration):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0, hand_size=1)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * (2 * duration)
    current = step(state, PlayCard(0))
    assert (current.energy, current.miracles, current.powers_played_this_combat) == (2, 0, 1)
    for turn in range(1, duration + 1):
        current = step(current, EndTurn())
        assert current.miracles == turn
        assert current.hand.count(STRIKE_WATCHER.key) == 2
        assert len(current.draw_pile) == 2 * (duration - turn)
        if turn < duration:
            assert current.timed_power_instances[0][1] == duration - turn
    assert current.exhaust_pile == [card.key]
    assert current.timed_power_instances == []
    assert current.active_powers == []
    assert current.powers_played_this_combat == 0


def test_two_devotions_keep_separate_expiration_and_miracle_cap():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0, hand_size=1)
    state.hand = [DEVOTION.key, DEVOTION.upgraded().key]
    state.draw_pile = [STRIKE_WATCHER.key] * 12
    current = step(step(state, PlayCard(0)), PlayCard(0))
    for _ in range(3):
        current = step(current, EndTurn())
    assert current.exhaust_pile == [DEVOTION.key]
    assert current.active_powers == [DEVOTION.upgraded().key]
    assert (current.miracles, current.powers_played_this_combat) == (5, 1)
    current = step(current, EndTurn())
    assert current.exhaust_pile == [DEVOTION.key, DEVOTION.upgraded().key]
    assert (current.miracles, current.energy, current.powers_played_this_combat) == (5, 3, 0)


def test_devotion_encoder_exposes_duration_and_nested_turn_start_effects():
    for card, duration in ((DEVOTION, 3), (DEVOTION.upgraded(), 4)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_TIMED_POWER
                   and token.resource == Resource.TURN_NUMBER
                   and token.amount == pytest.approx(math.log1p(duration))
                   for token in tokens)
        assert any(token.trigger == Trigger.TURN_START_AFTER_DRAW for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_MIRACLES for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
        assert any(token.kind == 96 for token in tokens)
