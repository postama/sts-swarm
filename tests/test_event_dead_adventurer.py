"""Source-verified six-face Dead Adventurer outcomes and die controls."""

from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (RoomKind, UseRelic, available_event_options, begin_combat,
                           choose_event_option, enter_room, finish_combat,
                           legal_actions, new_run, start_event)
from spire_rl.game.content.board_game.events import DEAD_ADVENTURER, EVENTS
from spire_rl.game.content.board_game.potions import GAMBLERS_BREW
from spire_rl.game.content.board_game.relics import (ANCHOR, GAMBLING_CHIP,
                                                       SSSERPENT_HEAD,
                                                       THE_ABACUS, TOOLBOX)


def _rolled(face, *, relics=(), potions=()):
    state = new_run((), {}, player_hp=10, floor_number=3,
                    relics=relics, potions=potions,
                    relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR})
    state = start_event(enter_room(state, RoomKind.EVENT), DEAD_ADVENTURER)
    assert available_event_options(state) == ("search", "leave_initial")
    state = choose_event_option(state, "search")
    assert 1 <= state.event_die_face <= 6
    return replace(state, event_die_face=face)


@pytest.mark.parametrize("face,choice,gold,relic,combat", [
    (1, "fight", 0, False, True), (2, "fight", 0, False, True),
    (3, "take_gold", 2, False, False), (4, "take_gold", 2, False, False),
    (5, "take_relic", 0, True, False), (6, "take_relic", 0, True, False),
])
def test_each_die_face_resolves_source_outcome(face, choice, gold, relic, combat):
    state = _rolled(face)
    assert choice in available_event_options(state)
    finished = choose_event_option(state, choice)
    assert finished.event_resolved
    assert finished.gold == gold
    assert bool(finished.pending_event_relic_key) == relic
    assert bool(finished.pending_event_encounter) == combat
    if combat:
        assert len(finished.elite_encounter_deck) == 2
        assert finished.pending_event_encounter_reward.gold == 2
        assert finished.pending_event_encounter_reward.relic
        battle = begin_combat(finished, finished.pending_event_encounter)
        battle.enemy_hp = 0
        rewards = finish_combat(finished, battle)
        assert rewards.pending_gold_rewards == (2,)
        assert rewards.pending_relic_rewards == (ANCHOR.key,)


def test_die_relics_and_brew_change_the_reward_category():
    abacus = _rolled(2, relics=(THE_ABACUS,))
    assert "abacus_to_gold" in available_event_options(abacus)
    assert choose_event_option(abacus, "abacus_to_gold").gold == 2
    toolbox = _rolled(1, relics=(TOOLBOX,))
    assert "toolbox_to_relic" in available_event_options(toolbox)
    assert choose_event_option(toolbox, "toolbox_to_relic").pending_event_relic_key == ANCHOR.key
    brew = _rolled(4, potions=(GAMBLERS_BREW,))
    brew = choose_event_option(brew, "use_gamblers_brew")
    assert len(brew.potions) == 0
    assert available_event_options(brew) == ("brew_fight", "brew_gold", "brew_relic")
    assert choose_event_option(brew, "brew_relic").pending_event_relic_key == ANCHOR.key


def test_chip_reroll_used_in_event_stays_spent_for_its_elite_combat():
    rolled = _rolled(1, relics=(GAMBLING_CHIP,))
    rerolled = choose_event_option(rolled, "reroll_chip")
    fought = choose_event_option(replace(rerolled, event_die_face=1), "fight")
    combat = begin_combat(fought, fought.pending_event_encounter, seed=4)
    assert combat.relic_uses == [1]
    assert combat.die_roll_locked
    assert UseRelic(0) not in legal_actions(combat)

    direct_fight = choose_event_option(_rolled(1, relics=(GAMBLING_CHIP,)), "fight")
    fresh = begin_combat(direct_fight, direct_fight.pending_event_encounter, seed=4)
    assert fresh.relic_uses == [0]
    assert UseRelic(0) in legal_actions(fresh)


def test_seeded_chip_reroll_changes_fight_result_to_relic_result():
    run = new_run((), {}, player_hp=10, floor_number=3, event_seed=3,
                  relics=(GAMBLING_CHIP,), relic_deck=(ANCHOR.key,),
                  relic_catalog={ANCHOR.key: ANCHOR})
    started = start_event(enter_room(run, RoomKind.EVENT), DEAD_ADVENTURER)
    rolled = choose_event_option(started, "search")
    assert rolled.event_die_face == 1
    assert "fight" in available_event_options(rolled)
    rerolled = choose_event_option(rolled, "reroll_chip")
    assert rerolled.event_die_rolls == (1, 5)
    assert "take_relic" in available_event_options(rerolled)
    assert "fight" not in available_event_options(rerolled)
    reward = choose_event_option(rerolled, "take_relic")
    assert reward.pending_event_relic_key == ANCHOR.key


@pytest.mark.parametrize("relic", (GAMBLING_CHIP, THE_ABACUS, TOOLBOX))
def test_event_die_relic_uses_carry_into_combat_by_effect_type(relic):
    rolled = _rolled(1, relics=(relic,))
    used = replace(rolled, used_event_die_relic_effects=frozenset({
        relic.active_effects[0].type}))
    fought = choose_event_option(used, "fight")
    combat = begin_combat(fought, fought.pending_event_encounter, seed=4)
    assert combat.relic_uses == [1]
    assert UseRelic(0) not in legal_actions(combat)


def test_first_exordium_event_is_skipped_without_drawing_an_elite():
    state = new_run((), {}, player_hp=10, gold=1, floor_number=2,
                    relics=(SSSERPENT_HEAD,))
    revealed = start_event(enter_room(state, RoomKind.EVENT), DEAD_ADVENTURER)
    assert revealed.active_event == DEAD_ADVENTURER
    assert available_event_options(revealed) == ("leave_initial",)
    with pytest.raises(ValueError, match="skip choice"):
        choose_event_option(revealed, "search")
    skipped = choose_event_option(revealed, "leave_initial")
    assert skipped.event_replacement_pending and not skipped.event_resolved
    assert skipped.gold == 1
    assert skipped.elite_encounter_deck == state.elite_encounter_deck
    assert skipped.pending_event_encounter is None


def test_dead_adventurer_registered_with_die_and_elite_tokens():
    assert EVENTS[DEAD_ADVENTURER.key] is DEAD_ADVENTURER
    tokens = mechanic_tokens(DEAD_ADVENTURER)
    assert any(token.kind == 225 and token.room_kind == RoomKind.ELITE
               for token in tokens)
    assert any(token.kind == 226 for token in tokens)
    assert any(token.kind == 318 for token in tokens)
