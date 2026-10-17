"""Sneaky leader summons from the same weighted team pool as Angry leader."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, new_game
from spire_rl.game.content.board_game.enemies import ENEMIES, SNEAKY_GREMLIN_LEADER
from spire_rl.game.content.board_game.enemies.angry_gremlin import TEAM_OPTIONS


def test_sneaky_leader_summons_two_without_replacement():
    assert ENEMIES[SNEAKY_GREMLIN_LEADER.key] is SNEAKY_GREMLIN_LEADER
    state = new_game(seed=2, deck=(), enemy=SNEAKY_GREMLIN_LEADER)
    assert (state.enemy_hp, state.enemy_attack) == (2, 2)
    assert len(state.enemy_members) == 3
    assert all(member.summoner_index == 0 for member in state.enemy_members[1:])
    assert len(state.summon_pools["gremlin_team"]) == 6
    assert all(member.definition in TEAM_OPTIONS for member in state.enemy_members[1:])
    assert any(token.effect_type == EffectType.SUMMON_ENEMY
               for token in mechanic_tokens(SNEAKY_GREMLIN_LEADER))
