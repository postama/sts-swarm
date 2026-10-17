"""Giant Head's registered elite encounter selects all three ascension forms."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, RoomKind, begin_combat, enter_room,
                           finish_combat, new_run)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS, GIANT_HEAD
from spire_rl.game.content.board_game.encounters.giant_head import make_giant_head_encounter
from spire_rl.game.content.board_game.powers import SLOW


@pytest.mark.parametrize("ascension,key,hp,smash", (
    (0, "BGGiantHead", 80, 7),
    (1, "BGGiantHead_a1", 85, 8),
    (12, "BGGiantHead_a12", 90, 9),
))
def test_giant_head_encounter_ascension_elite_reward_and_model_inputs(
        ascension, key, hp, smash):
    encounter = make_giant_head_encounter(ascension)
    if ascension == 0:
        assert ENCOUNTERS[encounter.key] is GIANT_HEAD
    run = enter_room(new_run((), {}, player_hp=30,
                             relic_deck=("BGBlood Vial",)), RoomKind.ELITE)
    combat = begin_combat(run, encounter)
    assert (combat.enemy_definition.key, combat.enemy_hp) == (key, hp)
    assert combat.enemy_power_stacks[SLOW.key] == 1
    assert combat.enemy_definition.scripted_moves[3].effects[0].amount == smash
    combat.enemy_hp = 0
    finished = finish_combat(run, combat)
    assert finished.pending_gold_rewards == (3,)
    assert finished.pending_relic_rewards == ("BGBlood Vial",)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in mechanic_tokens(encounter))
