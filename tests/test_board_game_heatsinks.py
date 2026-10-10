import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           PlayCard, Target, Trigger, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, DAZED, HEATSINKS
from spire_rl.game.content.board_game.cards.heatsinks import POWER


def test_heatsinks_does_not_draw_itself_and_stacks_on_later_powers():
    assert CARDS[HEATSINKS.key] is HEATSINKS
    assert CARDS[HEATSINKS.upgrade.key] is HEATSINKS.upgrade
    state = new_game(deck=(), cards=CARDS, enemy_attack=0)
    state.hand = [HEATSINKS.key, HEATSINKS.upgrade.key, "BGAfterImage+"]
    state.draw_pile = ["BGStrike_B"] * 7
    first = step(state, PlayCard(0))
    assert first.hand == [HEATSINKS.upgrade.key, "BGAfterImage+"]
    assert first.draw_pile == state.draw_pile
    assert first.power_stacks[POWER.key] == 2
    second = step(first, PlayCard(0))
    assert second.hand == ["BGAfterImage+", "BGStrike_B", "BGStrike_B"]
    assert second.power_stacks[POWER.key] == 5
    assert len(second.draw_pile) == 5
    third = step(second, PlayCard(0))
    assert third.power_stacks[POWER.key] == 5
    assert third.hand == ["BGStrike_B"] * 7
    assert third.draw_pile == []


def test_heatsinks_draw_occurs_after_played_power_effects():
    generated = CardDefinition("generate-then-draw", 0, (
        Effect(EffectType.ADD_TO_DRAW_TOP, 1, Target.SELF, card=DAZED),
    ), power=True, card_kind=CardKind.POWER)
    cards = dict(CARDS)
    cards[generated.key] = generated
    state = new_game(deck=(), cards=cards, enemy_attack=0)
    state.hand = [HEATSINKS.key, generated.key]
    first = step(state, PlayCard(0))
    second = step(first, PlayCard(0))
    assert second.hand == [DAZED.key]
    assert second.draw_pile == []


def test_heatsinks_encoder_keeps_draw_amount_and_power_trigger():
    for card, draw in ((HEATSINKS, 2), (HEATSINKS.upgrade, 3)):
        assert card.kind == CardKind.POWER
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.APPLY_POWER
                   and token.amount == math.log1p(draw) for token in tokens)
        assert any(token.trigger == Trigger.POWER_CARD_PLAYED for token in tokens)
        assert any(token.effect_type == EffectType.DRAW_CARDS for token in tokens)
        assert any(token.kind == 40 for token in tokens)
