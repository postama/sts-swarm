import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, EndTurn, PlayCard,
                           PowerDefinition, Resource, Target, Trigger,
                           TriggeredEffect, new_game, step)
from spire_rl.game.content.board_game.cards import BURN, CARDS
from spire_rl.game.content.board_game.cards.the_bomb import CARD, UPGRADED
from spire_rl.game.content.board_game.powers.the_bomb import POWER
from spire_rl.game.engine import _resolve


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


def test_lethal_bomb_ends_combat_before_burn_in_hand():
    state = new_game(deck=(), cards=CARDS, enemy_hp=5, enemy_attack=0)
    state.hand = [BURN.key]
    _resolve(state, Effect(EffectType.APPLY_TIMED_POWER, 1, Target.SELF, power=POWER))
    won = step(state, EndTurn())
    assert won.winner == "player"
    assert won.player_hp == state.player_hp
    assert won.hand == [BURN.key]


def test_lethal_bomb_skips_later_end_turn_power():
    later = PowerDefinition("later-hp-loss", (), (
        TriggeredEffect(Trigger.END_TURN_BEFORE_CARDS, 1.0,
                        (Effect(EffectType.LOSE_HP, 1, Target.SELF),)),
    ))
    state = new_game(deck=(), cards=CARDS, enemy_hp=5, enemy_attack=0)
    _resolve(state, Effect(EffectType.APPLY_TIMED_POWER, 1, Target.SELF, power=POWER))
    state.timed_power_instances.append((later, 1, None))
    won = step(state, EndTurn())
    assert won.winner == "player"
    assert won.player_hp == state.player_hp
