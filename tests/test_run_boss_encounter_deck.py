"""Pinned Act boss lists resolve to board-game encounter definitions."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ASCENSION_DOUBLE_BOSS, ActKey, Resource, RoomKind, RunRegion,
                           advance_region, begin_combat, draw_next_encounter,
                           enter_room, finish_combat, new_run, start_second_boss)
from spire_rl.game.content.board_game.boss_encounters import BOSS_FACTORIES
from spire_rl.game.encounter_deck import shuffled_boss_encounter_deck
from spire_rl.game.rng import RNG


@pytest.mark.parametrize("region,expected", (
    (RunRegion.EXORDIUM, {"BoardGame:TheGuardian", "BoardGame:Hexaghost",
                          "BoardGame:SlimeBoss"}),
    (RunRegion.CITY, {"BoardGame:Automaton", "BoardGame:Collector",
                      "BoardGame:Champ"}),
    (RunRegion.BEYOND, {"BoardGame:Awakened One", "BoardGame:Time Eater",
                        "BoardGame:Donu and Deca"}),
    (RunRegion.ENDING, {"BoardGame:The Heart"}),
))
def test_source_boss_lists_have_playable_definitions(region, expected):
    bosses = shuffled_boss_encounter_deck(region, RNG(37))
    assert len(bosses) == 3
    assert set(bosses) == expected
    assert set(bosses) <= BOSS_FACTORIES.keys()
    assert bosses == shuffled_boss_encounter_deck(region, RNG(37))


@pytest.mark.parametrize("region", (RunRegion.EXORDIUM, RunRegion.CITY,
                                    RunRegion.BEYOND))
def test_boss_draw_consumes_one_and_uses_ascension_variant(region):
    state = new_run((), {}, player_hp=20, region=region,
                    ascension=11, monster_seed=43)
    first_key = state.boss_encounter_deck[0]
    drawn, boss = draw_next_encounter(state, RoomKind.BOSS)
    assert boss == BOSS_FACTORIES[first_key](11)
    assert drawn.boss_encounter_deck == state.boss_encounter_deck[1:]
    assert drawn.normal_encounter_deck == state.normal_encounter_deck
    assert drawn.elite_encounter_deck == state.elite_encounter_deck
    assert any(token.resource == Resource.ENEMY_HP
               for token in mechanic_tokens(boss))
    assert state.boss_encounter_deck == shuffled_boss_encounter_deck(
        region, RNG(43))


def test_entering_next_act_refreshes_boss_list():
    state = new_run((), {}, player_hp=10, monster_seed=9)
    first, _ = draw_next_encounter(state, RoomKind.BOSS)
    second, _ = draw_next_encounter(first, RoomKind.BOSS)
    assert len(second.boss_encounter_deck) == 1
    city = advance_region(second, RunRegion.CITY)
    assert set(city.boss_encounter_deck) == {
        "BoardGame:Automaton", "BoardGame:Collector", "BoardGame:Champ"}
    assert len(state.boss_encounter_deck) == 3
    assert city == advance_region(second, RunRegion.CITY)


def test_exhausted_boss_list_cannot_repeat_a_boss():
    state = new_run((), {}, player_hp=10, boss_encounter_deck=(
        "BoardGame:Hexaghost",))
    drawn, boss = draw_next_encounter(state, RoomKind.BOSS)
    assert boss.key == "BoardGame:Hexaghost"
    assert drawn.boss_encounter_deck == ()
    with pytest.raises(ValueError, match="boss encounter deck is empty"):
        draw_next_encounter(drawn, RoomKind.BOSS)


def _win_boss(state, encounter):
    combat = begin_combat(state, encounter)
    combat.enemy_hp = 0
    for member in combat.enemy_members:
        member.hp = 0
    return finish_combat(state, combat, ascension=state.ascension)


def test_ascension_13_fights_different_act_iii_boss_before_progressing():
    state = enter_room(new_run((), {}, player_hp=20, region=RunRegion.BEYOND,
                               ascension=13, monster_seed=43), RoomKind.BOSS)
    drawn, first = draw_next_encounter(state, RoomKind.BOSS)
    won_first = _win_boss(drawn, first)
    assert won_first.bosses_defeated_in_region == 1
    assert won_first.pending_second_boss
    with pytest.raises(ValueError, match="second Act III boss"):
        advance_region(won_first, RunRegion.ENDING)
    with pytest.raises(ValueError, match="second Act III boss"):
        enter_room(won_first, RoomKind.EVENT)
    with pytest.raises(ValueError, match="second Act III boss"):
        begin_combat(won_first, first)
    with pytest.raises(ValueError, match="second Act III boss"):
        draw_next_encounter(won_first, RoomKind.BOSS)
    second_state, second = start_second_boss(won_first)
    assert second.key != first.key
    assert second.key == state.boss_encounter_deck[1]
    assert len(second_state.boss_encounter_deck) == 1
    assert not second_state.pending_second_boss
    with pytest.raises(ValueError, match="selected second Act III boss"):
        begin_combat(second_state, first)
    old_combat = begin_combat(drawn, first)
    old_combat.enemy_hp = 0
    for member in old_combat.enemy_members:
        member.hp = 0
    with pytest.raises(ValueError, match="selected second Act III boss"):
        finish_combat(second_state, old_combat)
    won_second = _win_boss(second_state, second)
    assert won_second.bosses_defeated_in_region == 2
    assert not won_second.pending_second_boss
    with pytest.raises(ValueError, match="no second Act III boss"):
        start_second_boss(won_second)
    with pytest.raises(ValueError, match="already defeated"):
        finish_combat(won_second, old_combat)
    with pytest.raises(ValueError, match="already defeated"):
        begin_combat(won_second, second)
    ending = advance_region(replace(won_second, act_keys=frozenset(ActKey)),
                            RunRegion.ENDING)
    assert ending.region == RunRegion.ENDING
    assert ending.bosses_defeated_in_region == 0


def test_lower_ascension_needs_only_one_act_iii_boss():
    state = enter_room(new_run((), {}, player_hp=20, region=RunRegion.BEYOND,
                               ascension=12, monster_seed=43), RoomKind.BOSS)
    drawn, first = draw_next_encounter(state, RoomKind.BOSS)
    won = _win_boss(drawn, first)
    assert won.bosses_defeated_in_region == 1
    assert not won.pending_second_boss
    assert enter_room(won, RoomKind.EVENT).current_room == RoomKind.EVENT


def test_double_boss_rule_encodes_threshold_region_count_and_distinctness():
    rule = ASCENSION_DOUBLE_BOSS
    assert (rule.minimum_ascension, rule.region, rule.bosses_required,
            rule.different_bosses) == (13, RunRegion.BEYOND, 2, True)
    tokens = mechanic_tokens(rule)
    assert any(token.kind == 280 and token.resource == Resource.ASCENSION_LEVEL
               and token.amount == math.log1p(13) for token in tokens)
    assert any(token.kind == 281 and token.resource == Resource.RUN_REGION
               and token.amount == math.log1p(int(RunRegion.BEYOND)) for token in tokens)
    assert any(token.kind == 282 and token.resource == Resource.BOSS_ENCOUNTER_DECK
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.kind == 283 and token.resource == Resource.BOSS_ENCOUNTER_DECK
               for token in tokens)
    assert SemanticEntityEncoder()(rule).shape == (64,)
