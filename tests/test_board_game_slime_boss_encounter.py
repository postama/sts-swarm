"""Slime Boss encounter's split children keep combat open until defeated."""

import pytest

from spire_rl.game import (CardDefinition, Effect, EffectType, EndTurn, PlayCard,
                           RoomKind, Target, begin_combat, enter_room,
                           finish_combat, new_run, step)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SLIME_BOSS
from spire_rl.game.content.board_game.encounters.slime_boss import make_slime_boss_encounter


LETHAL = CardDefinition("slime_boss_encounter_lethal", 0, (
    Effect(EffectType.DEAL_DAMAGE, 30, Target.ENEMY),
))


@pytest.mark.parametrize("ascension,key,hp,slimed", (
    (0, "BGSlimeBoss", 22, 3),
    (10, "BGSlimeBoss_a10", 23, 4),
))
def test_slime_boss_encounter_split_and_gold(ascension, key, hp, slimed):
    encounter = make_slime_boss_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is SLIME_BOSS
    run = enter_room(new_run((LETHAL.key,), {LETHAL.key: LETHAL},
                             player_hp=30), RoomKind.BOSS)
    combat = begin_combat(run, encounter, seed=5)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_definition.scripted_moves[0].effects[0].amount == slimed
    combat.hand = [LETHAL.key]
    combat = step(combat, PlayCard(0))
    assert combat.enemy_pending_lethal_move and combat.winner is None
    combat = step(combat, EndTurn())
    assert [member.hp for member in combat.enemy_members[1:]] == [12, 5, 5]
    for index in (1, 2, 3):
        combat.hand = [LETHAL.key]
        combat = step(combat, PlayCard(0, enemy_index=index))
    assert combat.winner == "player"
    assert finish_combat(run, combat).pending_gold_rewards == (3,)
