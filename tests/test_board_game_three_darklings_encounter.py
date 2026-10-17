"""The registered group uses three patterns and wins only when all are down."""

from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, RoomKind,
                           Target, begin_combat, enter_room, finish_combat,
                           new_run, step)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, THREE_DARKLINGS
from spire_rl.game.content.board_game.potions import BLOCK_POTION


STRIKE = CardDefinition("darkling_encounter_strike", 0, (
    Effect(EffectType.DEAL_DAMAGE, 20, Target.ENEMY),
))


def test_three_darklings_patterns_group_defeat_and_potion_reward():
    assert ENCOUNTERS[THREE_DARKLINGS.key] is THREE_DARKLINGS
    run = enter_room(new_run((STRIKE.key,) * 3, {STRIKE.key: STRIKE},
                             player_hp=30,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, THREE_DARKLINGS)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGDarkling_2S3", "BGDarkling_32S", "BGDarkling_S32"]
    combat.hand = [STRIKE.key] * 3
    combat = step(combat, PlayCard(0, enemy_index=0))
    assert combat.enemy_half_dead and combat.winner is None
    combat = step(combat, PlayCard(0, enemy_index=1))
    assert combat.enemy_members[1].half_dead and combat.winner is None
    combat = step(combat, PlayCard(0, enemy_index=2))
    assert combat.winner == "player"
    assert finish_combat(run, combat).pending_potion_rewards == (BLOCK_POTION,)
