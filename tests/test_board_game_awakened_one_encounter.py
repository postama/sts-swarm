"""The boss encounter includes both Cultists and Awakened One's two phases."""

import pytest

from spire_rl.game import Effect, EffectType, EndTurn, RoomKind, Target, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import AWAKENED_ONE, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.awakened_one import make_awakened_one_encounter
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,boss_key", (
    (0, "BGAwakenedOne"), (10, "BGAwakenedOne_a10"),
))
def test_awakened_one_encounter_cultists_rebirth_and_reward(ascension, boss_key):
    encounter = make_awakened_one_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is AWAKENED_ONE
    run = enter_room(new_run((), {}, player_hp=100), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGCultist", "BGCultist", boss_key]
    assert [member.ritual for member in combat.enemy_members[:2]] == [1, 1]
    combat.switch_enemy(2)
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 50, Target.ENEMY))
    assert combat.enemy_pending_lethal_move
    assert combat.winner is None
    combat = step(combat, EndTurn())
    assert combat.enemy_members[2].hp == 0
    assert combat.enemy_members[3].definition.key == (
        "BGAwakenedOne2_a10" if ascension >= 10 else "BGAwakenedOne2")
    assert combat.enemy_members[3].hp == 50
    combat.switch_enemy(3)
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 50, Target.ENEMY))
    assert combat.winner is None
    for index in (0, 1):
        combat.switch_enemy(index)
        _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 9, Target.ENEMY))
    assert combat.winner == "player"
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_relic_rewards == ()
