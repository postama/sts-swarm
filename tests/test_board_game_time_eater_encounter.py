"""Time Eater's boss encounter selects the A10 form and requires two defeats."""

import pytest

from spire_rl.game import Effect, EffectType, RoomKind, Target, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, TIME_EATER
from spire_rl.game.content.board_game.encounters.time_eater import make_time_eater_encounter
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,key,hp,healed", (
    (0, "BGTimeEater", 60, 30),
    (10, "BGTimeEater_a10", 64, 32),
))
def test_time_eater_encounter_rebirth_then_boss_reward(
        ascension, key, hp, healed):
    encounter = make_time_eater_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is TIME_EATER
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert combat.enemy_hp == healed
    assert combat.winner is None
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, healed, Target.ENEMY))
    assert combat.winner == "player"
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_relic_rewards == ()
