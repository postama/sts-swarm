"""Angry Gremlin's registered team summons two allies and awards two gold."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ANGRY_GREMLIN_TEAM, ENCOUNTERS
from spire_rl.game.content.board_game.enemies.angry_gremlin import ANGRY


def test_angry_gremlin_team_summons_power_and_reward():
    assert ENCOUNTERS[ANGRY_GREMLIN_TEAM.key] is ANGRY_GREMLIN_TEAM
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, ANGRY_GREMLIN_TEAM, seed=3)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (
        "BGGremlinAngry_leader", 4)
    assert combat.enemy_power_stacks[ANGRY.key] == 1
    assert len(combat.enemy_members) == 3
    assert all(member.summoner_index == 0 for member in combat.enemy_members[1:])
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               for token in mechanic_tokens(ANGRY_GREMLIN_TEAM))
    combat.enemy_hp = 0
    for member in combat.enemy_members[1:]:
        member.hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
