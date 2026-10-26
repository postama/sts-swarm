import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Trigger,
                           begin_combat, finish_combat, new_game, new_run, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import BLACK_BLOOD, RELICS


def test_boss_relic_is_not_eligible_as_event_payment():
    assert BLACK_BLOOD.usable_as_payment is False


def test_black_blood_heals_two_on_victory_without_exceeding_max_hp():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(BLACK_BLOOD,), enemy_hp=1,
                     player_hp=3, player_max_hp=4, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", 4)


@pytest.mark.parametrize(("starting_hp", "expected_hp"), ((2, 4), (4, 5)))
def test_black_blood_two_hp_heal_persists_to_run(starting_hp, expected_hp):
    assert RELICS[BLACK_BLOOD.key] is BLACK_BLOOD
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=starting_hp,
                  player_max_hp=5, relics=(BLACK_BLOOD,))
    combat = begin_combat(run, EnemyDefinition("black-blood-dummy", 1, 0))
    won = step(combat, PlayCard(combat.hand.index(STRIKE_RED.key)))
    assert (won.winner, won.player_hp) == ("player", expected_hp)
    assert finish_combat(run, won).player_hp == expected_hp
    tokens = mechanic_tokens(BLACK_BLOOD)
    assert any(token.trigger == Trigger.VICTORY for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.amount == math.log1p(2) for token in tokens)
