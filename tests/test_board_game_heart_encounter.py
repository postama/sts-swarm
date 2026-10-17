"""Heart boss encounter preserves its A11 damage budget and reward key."""

import pytest

from spire_rl.game import Effect, EffectType, RoomKind, Target, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THE_HEART
from spire_rl.game.content.board_game.encounters.the_heart import make_heart_encounter
from spire_rl.game.content.board_game.powers import BEAT_OF_DEATH, INVINCIBLE_ENEMY
from spire_rl.game.engine import _resolve


@pytest.mark.parametrize("ascension,key,hp,budget", (
    (0, "BGCorruptHeart", 100, 50),
    (11, "BGCorruptHeart_a11", 120, 60),
))
def test_heart_encounter_ascension_budget_and_boss_reward(
        ascension, key, hp, budget):
    encounter = make_heart_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is THE_HEART
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_power_stacks[INVINCIBLE_ENEMY.key] == budget
    assert combat.enemy_power_stacks[BEAT_OF_DEATH.key] == 1
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert combat.enemy_hp == hp - budget
    assert combat.winner is None
    _resolve(combat, Effect(EffectType.REMOVE_POWER, 0, Target.ENEMY,
                            power=INVINCIBLE_ENEMY))
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, hp, Target.ENEMY))
    assert combat.winner == "player"
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_relic_rewards == ()
