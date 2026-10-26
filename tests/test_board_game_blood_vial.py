import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EnemyDefinition, PlayCard, Trigger,
                           begin_combat, finish_combat, new_game, new_run, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.relics import BLOOD_VIAL, RELICS


def test_blood_vial_heals_one_at_combat_start_without_overhealing():
    state = new_game(deck=("strike",), relics=(BLOOD_VIAL,),
                     player_hp=28, player_max_hp=30)
    assert state.player_hp == 29
    state = new_game(deck=("strike",), relics=(BLOOD_VIAL,),
                     player_hp=30, player_max_hp=30)
    assert state.player_hp == 30


def test_blood_vial_start_heal_carries_to_run_after_victory():
    assert RELICS[BLOOD_VIAL.key] is BLOOD_VIAL
    run = new_run((STRIKE_RED.key,), CARDS, player_hp=2,
                  player_max_hp=3, relics=(BLOOD_VIAL,))
    combat = begin_combat(run, EnemyDefinition("vial-dummy", 1, 0))
    assert (run.player_hp, combat.player_hp) == (2, 3)
    won = step(combat, PlayCard(combat.hand.index(STRIKE_RED.key)))
    assert finish_combat(run, won).player_hp == 3
    tokens = mechanic_tokens(BLOOD_VIAL)
    assert any(token.trigger == Trigger.COMBAT_START for token in tokens)
    assert any(token.effect_type == EffectType.HEAL
               and token.amount == math.log1p(1) for token in tokens)
