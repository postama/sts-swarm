"""Colosseum uses the physical lists and its source's reward routing."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (RoomKind, available_event_options, begin_combat,
                           choose_event_option, EffectType, enter_room,
                           finish_combat, new_run, Resource, start_event)
from spire_rl.game.content.board_game.encounters import ENCOUNTERS
from spire_rl.game.content.board_game.events import COLOSSEUM, EVENTS
from spire_rl.game.content.board_game.relics import ANCHOR


@pytest.mark.parametrize("choice,kind,relic", [
    ("warm_up", RoomKind.COMBAT, False),
    ("main_event", RoomKind.ELITE, True),
])
def test_colosseum_consumes_selected_deck_and_uses_event_rewards(choice, kind, relic):
    state = new_run((), {}, player_hp=10,
                    relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR})
    normal_top = state.normal_encounter_deck[0]
    elite_top = state.elite_encounter_deck[0]
    state = start_event(enter_room(state, RoomKind.EVENT), COLOSSEUM)
    assert available_event_options(state) == ("continue",)
    state = choose_event_option(state, "continue")
    assert available_event_options(state) == ("warm_up", "main_event")
    state = choose_event_option(state, choice)
    assert state.event_resolved
    assert state.pending_event_encounter.key == (normal_top if kind == RoomKind.COMBAT else elite_top)
    assert len(state.normal_encounter_deck) == (12 if kind == RoomKind.COMBAT else 13)
    assert len(state.elite_encounter_deck) == (2 if kind == RoomKind.ELITE else 3)
    assert state.pending_event_encounter_reward.relic == relic
    assert state.pending_event_encounter_reward.gold == 0
    combat = begin_combat(state, state.pending_event_encounter)
    assert combat.encounter_reward == state.pending_event_encounter_reward
    combat.enemy_hp = 0
    finished = finish_combat(state, combat)
    assert finished.pending_gold_rewards == ()
    assert finished.pending_relic_rewards == ((ANCHOR.key,) if relic else ())
    # Source asks for Rare, but AbstractBGRelic's patch draws all non-boss
    # tiers from one physical deck; Anchor (Common) is therefore possible.


def test_colosseum_is_registered_and_source_encounters_exist():
    assert EVENTS[COLOSSEUM.key] is COLOSSEUM
    assert all(key in ENCOUNTERS for key in
               new_run((), {}, player_hp=10).normal_encounter_deck)
    tokens = mechanic_tokens(COLOSSEUM)
    assert {token.room_kind for token in tokens if token.kind == 225} == {
        RoomKind.COMBAT, RoomKind.ELITE}
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               and token.resource == Resource.OWNED_RELICS for token in tokens)
