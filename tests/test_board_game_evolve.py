import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, EffectType, PlayCard, PotionDefinition,
                           Target, Trigger, UsePotion, new_game, step)
from spire_rl.game.content.board_game.cards import (BURN, CARDS, DAZED,
                                                    EVOLVE, SLIMED, VOID_CARD)
from spire_rl.game.content.board_game.cards.evolve import POWER
from spire_rl.game.definitions import CardTag, Effect


DRAW = PotionDefinition("draw-one", (Effect(EffectType.DRAW_CARDS, 1, Target.SELF),))


@pytest.mark.parametrize("card,cost", ((EVOLVE, 1), (EVOLVE.upgrade, 0)))
@pytest.mark.parametrize("status", (DAZED, BURN, SLIMED, VOID_CARD))
def test_evolve_draws_one_extra_after_status_is_drawn(card, cost, status):
    assert CARDS[card.key] is card
    assert card.kind == CardKind.POWER
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,), enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = ["BGStrike_R", status.key]
    powered = step(state, PlayCard(0))
    assert powered.energy == state.energy - cost
    assert powered.power_stacks[POWER.key] == 1
    after = step(powered, UsePotion(0))
    assert after.draw_pile == []
    assert "BGStrike_R" in after.hand
    if status is VOID_CARD:
        assert status.key not in after.hand + after.exhaust_pile
    else:
        assert status.key in after.hand


def test_evolve_stacks_and_excludes_curses():
    state = new_game(deck=(), cards=CARDS, potions=(DRAW,), enemy_attack=0)
    state.hand = [EVOLVE.key, EVOLVE.upgrade.key]
    state.draw_pile = ["BGStrike_R", "BGDefend_R", DAZED.key]
    powered = step(step(state, PlayCard(0)), PlayCard(0))
    assert powered.power_stacks[POWER.key] == 2
    after = step(powered, UsePotion(0))
    assert after.hand == [DAZED.key, "BGDefend_R", "BGStrike_R"]


def test_evolve_excludes_unmarked_status_cards():
    surrogate = CardDefinition("surrogate-status", 0, (), playable=False,
                               card_kind=CardKind.STATUS)
    cards = {**CARDS, surrogate.key: surrogate}
    state = new_game(deck=(), cards=cards, potions=(DRAW,), enemy_attack=0)
    state.hand = [EVOLVE.key]
    state.draw_pile = ["BGStrike_R", surrogate.key]
    after = step(step(state, PlayCard(0)), UsePotion(0))
    assert after.hand == [surrogate.key]
    assert after.draw_pile == ["BGStrike_R"]


def test_evolve_encoder_shows_status_draw_condition_and_upgrade_cost():
    for card, cost in ((EVOLVE, 1), (EVOLVE.upgrade, 0)):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER for token in tokens)
        assert any(token.trigger == Trigger.CARD_DRAW for token in tokens)
        assert any(token.kind == 301 and token.card_tag == CardTag.BOARD_GAME_STATUS
                   for token in tokens)
        assert any(token.kind == 3 and token.amount == math.log1p(cost)
                   for token in tokens)
