import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, EndTurn, PlayCard, Resource, Stance, new_game, step
from spire_rl.game.content.board_game.cards import (CARDS, CRESCENDO,
                                                     FLURRY_OF_BLOWS, TRANQUILITY)


@pytest.mark.parametrize(("card", "changed", "damage"), (
    (FLURRY_OF_BLOWS, False, 1),
    (FLURRY_OF_BLOWS, True, 2),
    (FLURRY_OF_BLOWS.upgraded(), False, 1),
    (FLURRY_OF_BLOWS.upgraded(), True, 3),
))
def test_flurry_uses_separate_hits_after_a_stance_change(card, changed, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key]
    state.enemy_block = 1
    state.stance_changed_this_turn = changed
    played = step(state, PlayCard(0))
    assert (played.enemy_hp, played.enemy_block, played.energy) == (
        10 - max(0, damage - 1), 0, 3)


def test_flurry_counts_a_prior_real_stance_change_and_wrath_bonus_per_hit():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [TRANQUILITY.key, FLURRY_OF_BLOWS.key]
    entered = step(state, PlayCard(0))
    assert (entered.stance, entered.stance_changed_this_turn) == (Stance.CALM, True)
    played = step(entered, PlayCard(0))
    assert played.enemy_hp == 8

    wrath = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    wrath.hand = [CRESCENDO.key, FLURRY_OF_BLOWS.key]
    entered_wrath = step(wrath, PlayCard(0))
    assert (entered_wrath.stance, entered_wrath.stance_changed_this_turn) == (
        Stance.WRATH, True)
    assert step(entered_wrath, PlayCard(0)).enemy_hp == 6


def test_flurry_variants_encode_each_hit_and_turn_condition():
    for card, expected_hits in ((FLURRY_OF_BLOWS, 2),
                                (FLURRY_OF_BLOWS.upgraded(), 3)):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert len([token for token in tokens if token.kind == 5
                    and token.effect_type == EffectType.DEAL_DAMAGE]) == expected_hits
        assert len([token for token in tokens if token.kind == 77
                    and token.resource == Resource.STANCE_CHANGED_THIS_TURN]) == expected_hits - 1


def test_flurry_bonus_requires_a_real_stance_change():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.stance = Stance.CALM
    state.hand = [TRANQUILITY.key, FLURRY_OF_BLOWS.key]
    unchanged = step(state, PlayCard(0))
    assert unchanged.stance == Stance.CALM
    assert not unchanged.stance_changed_this_turn
    played = step(unchanged, PlayCard(0))
    assert played.enemy_hp == 9


def test_flurry_bonus_expires_at_turn_end():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [FLURRY_OF_BLOWS.upgrade.key]
    state.stance_changed_this_turn = True
    ended = step(state, EndTurn())
    assert not ended.stance_changed_this_turn
    ended.hand = [FLURRY_OF_BLOWS.upgrade.key]
    played = step(ended, PlayCard(0))
    assert played.enemy_hp == 9
