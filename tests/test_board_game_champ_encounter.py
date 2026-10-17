"""Champ boss uses its A10 HP and one-time phase transition."""

import pytest

from spire_rl.game import Effect, EffectType, RoomKind, Target, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import CHAMP, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.champ import make_champ_encounter
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,key,hp", (
    (0, "BGChamp", 40), (10, "BGChamp_a10", 45),
))
def test_champ_encounter_two_defeats_and_gold(ascension, key, hp):
    encounter = make_champ_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is CHAMP
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert (combat.enemy_hp, combat.enemy_first_defeat_used) == (hp, True)
    assert combat.enemy_move_index == 3
    assert combat.winner is None
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert combat.winner == "player"
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
