import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Stance, Trigger, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, LIKE_WATER, TRANQUILITY
from spire_rl.game.content.board_game.powers import LIKE_WATER as LIKE_WATER_POWER


@pytest.mark.parametrize(("card", "stacks", "expected_hp"), (
    (LIKE_WATER, 1, 29), (LIKE_WATER.upgraded(), 2, 30),
))
def test_like_water_card_blocks_after_entering_calm(card, stacks, expected_hp):
    state = new_game(deck=(), cards=CARDS, enemy_attack=2)
    state.hand = [card.key, TRANQUILITY.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[LIKE_WATER_POWER.key] == stacks
    calm = step(powered, PlayCard(0))
    assert calm.stance == Stance.CALM
    ended = step(calm, EndTurn())
    assert ended.player_hp == expected_hp


def test_like_water_card_encodes_end_turn_calm_block():
    for card in (LIKE_WATER, LIKE_WATER.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_POWER
                   for token in tokens)
        assert any(token.trigger == Trigger.END_TURN_BEFORE_CARDS for token in tokens)
        assert any(token.kind == 80 and token.stance == Stance.CALM
                   for token in tokens)
        assert any(token.kind == 5 and token.effect_type == EffectType.GAIN_BLOCK
                   for token in tokens)
