"""The hard Jaw Worm trio preserves three distinct source move orders."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, JAW_WORMS_HARD


def test_hard_jaw_worms_have_distinct_patterns_and_gold_reward():
    assert ENCOUNTERS[JAW_WORMS_HARD.key] is JAW_WORMS_HARD
    assert [enemy.key for enemy in JAW_WORMS_HARD.enemies] == [
        "BGJawWorm_d2_SDA", "BGJawWorm_d2_DAS", "BGJawWorm_d2_ASD"]
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, JAW_WORMS_HARD)
    assert [member.hp for member in combat.enemy_members] == [10, 10, 10]
    assert [member.definition.moves[0].key for member in combat.enemy_members] == [
        "bellow", "thrash", "chomp"]
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    combat.enemy_members[2].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (2,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(JAW_WORMS_HARD)) == 3
