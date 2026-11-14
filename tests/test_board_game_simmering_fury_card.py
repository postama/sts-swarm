import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, PlayCard, Stance, new_game, step
from spire_rl.game.content.board_game.cards import (CARDS, CRESCENDO,
                                                     FLURRY_OF_BLOWS,
                                                     SIMMERING_FURY,
                                                     STRIKE_WATCHER)
from spire_rl.game.content.board_game.powers import SIMMERING_FURY as POWER


@pytest.mark.parametrize(("card", "damage"), (
    (SIMMERING_FURY, 3), (SIMMERING_FURY.upgraded(), 4),
))
def test_simmering_fury_card_increases_attack_damage_in_wrath(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [card.key, CRESCENDO.key, STRIKE_WATCHER.key]
    powered = step(state, PlayCard(0))
    assert powered.power_stacks[POWER.key] == damage - 2
    entered = step(powered, PlayCard(0))
    assert entered.stance == Stance.WRATH
    attacked = step(entered, PlayCard(0))
    assert (attacked.enemy_hp, attacked.energy) == (10 - damage, 0)


def test_simmering_fury_has_no_damage_bonus_outside_wrath():
    state = new_game(deck=(), cards=CARDS, enemy_hp=10, enemy_attack=0)
    state.hand = [SIMMERING_FURY.key, STRIKE_WATCHER.key]
    powered = step(state, PlayCard(0))
    assert step(powered, PlayCard(0)).enemy_hp == 9


def test_simmering_fury_variants_encode_wrath_damage_power():
    for card in (SIMMERING_FURY, SIMMERING_FURY.upgraded()):
        assert CARDS[card.key] is card
        tokens = mechanic_tokens(card)
        assert any(token.kind == 5 and token.effect_type == EffectType.APPLY_POWER
                   for token in tokens)
        assert any(token.kind == 81 and token.effect_type == EffectType.DEAL_DAMAGE
                   and token.stance == Stance.WRATH for token in tokens)


@pytest.mark.parametrize(("card", "damage"), (
    (SIMMERING_FURY, 6), (SIMMERING_FURY.upgraded(), 8),
))
def test_simmering_fury_boosts_each_separate_wrath_hit(card, damage):
    state = new_game(deck=(), cards=CARDS, enemy_hp=20, enemy_attack=0)
    state.hand = [card.key, CRESCENDO.key, FLURRY_OF_BLOWS.key]

    powered = step(state, PlayCard(0))
    entered = step(powered, PlayCard(0))
    played = step(entered, PlayCard(0))

    assert played.enemy_hp == 20 - damage
