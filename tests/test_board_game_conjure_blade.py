"""Conjure Blade's X-cost bonus is applied to starter Strikes."""

import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardTag, EffectType, PlayCard, RelicDefinition,
                           Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import (APOTHEOSIS, CARDS,
                                                    CONJURE_BLADE, STRIKE_RED)
from spire_rl.game.content.board_game.powers import CONJURE_BLADE as CONJURE_POWER


def test_conjure_blade_x_energy_scales_starter_strikes_and_spends_only_x():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20)
    state.hand = [CONJURE_BLADE.key, STRIKE_RED.key]
    powered = step(state, PlayCard(0, x_energy=2))
    assert (powered.energy, powered.power_stacks[CONJURE_POWER.key]) == (1, 3)
    assert powered.active_powers == [CONJURE_BLADE.key]
    result = step(powered, PlayCard(0))
    assert (result.enemy_hp, result.energy) == (16, 0)


def test_upgraded_conjure_blade_at_zero_energy_and_relic_x_bonus():
    upgraded = CONJURE_BLADE.upgrade
    assert upgraded is not None and CARDS[upgraded.key] is upgraded
    relic = RelicDefinition("test-conjure-x-bonus", (), x_effect_bonus=2)
    state = new_game(deck=(), cards=CARDS, relics=(relic,), enemy_hp=20)
    state.hand = [upgraded.key, STRIKE_RED.key]
    powered = step(state, PlayCard(0, x_energy=0))
    assert (powered.energy, powered.power_stacks[CONJURE_POWER.key]) == (3, 4)
    result = step(powered, PlayCard(0))
    assert result.enemy_hp == 15


def test_conjure_blade_zero_x_bonus_stacks_with_apotheosis():
    state = new_game(deck=(), cards=CARDS, enemy_hp=20)
    state.hand = [CONJURE_BLADE.key, APOTHEOSIS.key, STRIKE_RED.key]
    conjured = step(state, PlayCard(0, x_energy=0))
    powered = step(conjured, PlayCard(0))
    attacked = step(powered, PlayCard(0))
    assert conjured.power_stacks[CONJURE_POWER.key] == 1
    assert attacked.enemy_hp == 17


def test_conjure_blade_encoder_exposes_x_damage_bonus_and_source_tag():
    tokens = mechanic_tokens(CONJURE_BLADE)
    assert any(token.effect_type == EffectType.APPLY_POWER
               and token.target == Target.SELF
               and token.x_amount_per_energy == math.log1p(1)
               and token.amount == math.log1p(1) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_CARD_DAMAGE_BONUS
               and token.card_tag == CardTag.STARTER_STRIKE for token in tokens)
    assert any(token.resource == Resource.ENERGY for token in tokens)
