"""Solo Snecko preserves die locked Confusion and one gold reward."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import EffectType, RoomKind, Trigger, begin_combat, enter_room, finish_combat, new_run
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, SNECKO


def test_snecko_encounter_confusion_inputs_and_reward():
    assert ENCOUNTERS[SNECKO.key] is SNECKO
    run = enter_room(new_run((), {}, player_hp=30), RoomKind.COMBAT)
    combat = begin_combat(run, SNECKO)
    assert (combat.enemy_definition.key, combat.enemy_hp) == ("BGSnecko", 23)
    assert [move.rolls for move in combat.enemy_definition.moves] == [
        (1, 2), (3, 4), (5, 6)]
    tokens = mechanic_tokens(SNECKO)
    assert sum(token.trigger == Trigger.DIE_LOCK and token.kind == 4
               for token in tokens) == 3
    assert sum(token.effect_type == EffectType.APPLY_POWER
               for token in tokens) == 3
    combat.enemy_hp = 0
    assert finish_combat(run, combat).pending_gold_rewards == (1,)
