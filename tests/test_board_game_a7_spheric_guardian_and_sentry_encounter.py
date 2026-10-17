"""The A7 encounter combines Guardian's starting Block with a D3 Sentry."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import RoomKind, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import (A7_SPHERIC_GUARDIAN_AND_SENTRY,
                                                        ENCOUNTERS)
from spire_rl.game.content.board_game.enemies import SPHERIC_GUARDIAN


def test_a7_spheric_guardian_and_sentry_source_order_and_reward():
    encounter = A7_SPHERIC_GUARDIAN_AND_SENTRY
    assert ENCOUNTERS[encounter.key] is encounter
    run = enter_room(new_run((), {}, player_hp=10), RoomKind.COMBAT)
    combat = begin_combat(run, encounter)
    assert combat.enemy_definition == SPHERIC_GUARDIAN
    assert combat.enemy_block == 10
    assert combat.enemy_barricade
    assert combat.enemy_members[1].definition.key == "BGSentry_D3"
    combat.enemy_hp = 0
    combat.enemy_members[1].hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(encounter)) == 2
