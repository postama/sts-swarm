"""Centurion A draws a Healer and reacts when that ally dies."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, RoomKind, Target, begin_combat,
                           enter_room, finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import CENTURION_A, ENCOUNTERS
from spire_rl.game.content.board_game.encounters.healer_pool import POOL
from spire_rl.game.engine import _resolve, _target_enemy


def test_centurion_a_healer_pool_ally_reaction_and_reward():
    assert ENCOUNTERS[CENTURION_A.key] is CENTURION_A
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=4), RoomKind.COMBAT)
    combat = begin_combat(run, CENTURION_A)
    assert combat.enemy_definition.key == "BGCenturion_B3"
    assert combat.enemy_members[1].definition in POOL.variants
    with _target_enemy(combat, 1):
        _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 12, Target.ENEMY))
    assert combat.enemy_strength == 1
    assert combat.enemy_ally_defeat_move_active
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
    assert sum(token.kind == 189 and token.probability == 0.5
               for token in mechanic_tokens(CENTURION_A)) == 2
