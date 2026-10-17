"""The two Fungi Beasts use the source's distinct fixed move sequences."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (Effect, EffectType, RoomKind, Target, begin_combat,
                           enter_room, finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, FUNGI_BEASTS
from spire_rl.game.content.board_game.enemies.fungi_beast import VARIANTS
from spire_rl.game.content.board_game.potions import BLOCK_POTION
from spire_rl.game.content.board_game.powers.spore_cloud import POWER as SPORE_CLOUD
from spire_rl.game.engine import _resolve


def test_fungi_beasts_keep_distinct_patterns_and_offer_gold_and_potion():
    assert ENCOUNTERS[FUNGI_BEASTS.key] is FUNGI_BEASTS
    assert FUNGI_BEASTS.enemies == VARIANTS[:2]
    run = enter_room(new_run((), {}, player_hp=10,
                             potion_deck=(BLOCK_POTION.key,)), RoomKind.COMBAT)
    combat = begin_combat(run, FUNGI_BEASTS)
    assert [member.definition.key for member in combat.enemy_members] == [
        "BGFungiBeast_21S", "BGFungiBeast_S21"]
    assert all(member.power_stacks.get(SPORE_CLOUD.key, 0) == 1
               for member in combat.enemy_members)
    _resolve(combat, Effect(EffectType.DEAL_DAMAGE, 5, Target.ENEMY))
    assert combat.enemy_hp == 0
    assert combat.player_vulnerable == 1
    combat.enemy_members[1].hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (1,)
    assert finished.pending_potion_rewards == (BLOCK_POTION,)
    assert sum(token.entity_type == 3 for token in mechanic_tokens(FUNGI_BEASTS)) == 2
