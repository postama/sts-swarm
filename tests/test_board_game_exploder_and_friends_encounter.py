"""Beyond Exploder group combines countdown, Dazed attacks, and Spiker pool."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, EXPLODER_AND_FRIENDS
from spire_rl.game.content.board_game.encounters.spiker_pool import POOL
from spire_rl.game.content.board_game.powers.explosive import POWER as EXPLOSIVE
from spire_rl.game.content.board_game.powers.spiker import POWER as SPIKER


def test_exploder_and_friends_source_members_powers_and_gold():
    assert ENCOUNTERS[EXPLODER_AND_FRIENDS.key] is EXPLODER_AND_FRIENDS
    run = enter_room(new_run((), {}, player_hp=20, monster_seed=10), RoomKind.COMBAT)
    combat = begin_combat(run, EXPLODER_AND_FRIENDS)
    assert [member.definition.key for member in combat.enemy_members[:2]] == [
        "BGExploder", "BGRepulsor_3D"]
    assert combat.enemy_members[2].definition in POOL.variants
    assert combat.enemy_members[0].power_stacks.get(EXPLOSIVE.key) == 3
    assert combat.enemy_members[2].power_stacks.get(SPIKER.key) == 1
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
    assert sum(token.kind == 189 and token.probability == 0.5
               for token in mechanic_tokens(EXPLODER_AND_FRIENDS)) == 2
