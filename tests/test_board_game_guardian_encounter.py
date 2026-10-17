"""Guardian boss shifts mode when its Block breaks and gives three gold."""

import pytest

from spire_rl.game import Effect, EffectType, EndTurn, RoomKind, Target, begin_combat, enter_room, finish_combat, new_run, step
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THE_GUARDIAN
from spire_rl.game.content.board_game.encounters.the_guardian import make_guardian_encounter
from spire_rl.game.content.board_game.powers import MODE_SHIFT
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,key,charge_block", (
    (0, "BGTheGuardian", 5), (10, "BGTheGuardian_a10", 6),
))
def test_guardian_encounter_block_break_and_gold(ascension, key, charge_block):
    encounter = make_guardian_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is THE_GUARDIAN
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, 40)
    assert combat.enemy_power_stacks[MODE_SHIFT.key] == 1
    combat = step(combat, EndTurn())
    assert combat.enemy_block == charge_block
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, charge_block, Target.ENEMY),
             attack=True)
    assert combat.enemy_block == 0
    assert combat.enemy_move_index == 2
    assert MODE_SHIFT.key not in combat.enemy_power_stacks
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 40, Target.ENEMY))
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
