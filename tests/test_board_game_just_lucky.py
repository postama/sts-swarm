import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import ChooseScryDiscards, EffectType, PlayCard, Resource, new_game, step
from spire_rl.game.content.board_game.cards import CARDS, JUST_LUCKY, STRIKE_WATCHER


@pytest.mark.parametrize(("card", "damage", "scry_count"), (
    (JUST_LUCKY, 1, 1), (JUST_LUCKY.upgraded(), 2, 2),
))
@pytest.mark.parametrize("roll", (1, 2, 3))
def test_just_lucky_low_roll_deals_damage_and_scries(card, damage, scry_count, roll):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.draw_pile = [STRIKE_WATCHER.key] * 2
    state.enemy_roll = roll
    pending = step(state, PlayCard(0))
    assert (pending.enemy_hp, pending.block, len(pending.pending_scry_cards)) == (
        20 - damage, 0, scry_count)
    chosen = step(pending, ChooseScryDiscards((0,)))
    assert len(chosen.draw_pile) == 1


@pytest.mark.parametrize(("card", "damage"), (
    (JUST_LUCKY, 1), (JUST_LUCKY.upgraded(), 2),
))
@pytest.mark.parametrize("roll", (4, 5, 6))
def test_just_lucky_high_roll_deals_damage_and_gains_block(card, damage, roll):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key]
    state.enemy_roll = roll
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.block, played.pending_scry_cards) == (
        20 - damage, 1, ())


def test_just_lucky_encoder_exposes_roll_condition_and_scry_quantity():
    for card, scry_count in ((JUST_LUCKY, 1), (JUST_LUCKY.upgraded(), 2)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.SCRY
                   and token.resource == Resource.DRAW_PILE_CARDS
                   and token.max_enemy_roll == pytest.approx(math.log1p(3))
                   and token.amount == pytest.approx(math.log1p(scry_count))
                   for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.min_enemy_roll == pytest.approx(math.log1p(4))
                   for token in tokens)
