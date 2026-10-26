import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Trigger,
                           begin_combat, finish_combat, new_game, new_run, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import BURNING_BLOOD, RELICS


def test_burning_blood_heals_one_on_victory():
    state = new_game(deck=(STRIKE_RED.key,), cards=CARDS,
                     relics=(BURNING_BLOOD,), enemy_hp=1,
                     player_hp=3, player_max_hp=5, hand_size=1)
    result = step(state, PlayCard(0))
    assert (result.winner, result.player_hp) == ("player", 4)


@pytest.mark.parametrize(("starting_hp", "expected_hp"), ((3, 4), (5, 5)))
def test_burning_blood_heal_caps_and_persists_to_run(starting_hp, expected_hp):
    assert RELICS[BURNING_BLOOD.key] is BURNING_BLOOD
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=starting_hp,
                  player_max_hp=5, relics=(BURNING_BLOOD,))
    combat = begin_combat(run, EnemyDefinition("blood-dummy", 1, 0))
    won = step(combat, PlayCard(combat.hand.index(STRIKE_RED.key)))
    assert (won.winner, won.player_hp) == ("player", expected_hp)
    finished = finish_combat(run, won)
    assert finished.player_hp == expected_hp
    assert run.player_hp == starting_hp
    tokens = mechanic_tokens(BURNING_BLOOD)
    assert any(token.trigger == Trigger.VICTORY for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.amount == math.log1p(1) for token in tokens)
