"""An event can select a reproducible combat with its own reward table."""

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, EncounterDefinition,
                           EncounterRewardDefinition, EnemyDefinition,
                           EventDefinition, EventOptionDefinition, Resource,
                           RoomKind, begin_combat, choose_event_option,
                           enter_room, finish_combat, new_run, start_event)
from spire_rl.game.content.board_game.relics import ANCHOR


LEFT = EncounterDefinition("left", (EnemyDefinition("left enemy", 1, 0),), (0,))
RIGHT = EncounterDefinition("right", (EnemyDefinition("right enemy", 1, 0),), (0,))
REWARD = EncounterRewardDefinition("event reward", relic=True)
EVENT = EventDefinition("combat event", (EventOptionDefinition(
    "fight", encounter_pool=(LEFT, RIGHT), combat_reward=REWARD),))


def _selected(seed):
    state = start_event(enter_room(new_run(
        (), {}, player_hp=10, event_seed=seed,
        relic_deck=(ANCHOR.key,), relic_catalog={ANCHOR.key: ANCHOR}),
        RoomKind.EVENT), EVENT)
    return choose_event_option(state, "fight")


def test_selected_combat_is_replayable_and_uses_event_reward():
    selected = _selected(0)
    assert selected == _selected(0)
    assert selected.event_resolved
    assert selected.pending_event_encounter in (LEFT, RIGHT)
    assert { _selected(seed).pending_event_encounter.key
             for seed in range(20) } == {LEFT.key, RIGHT.key}
    with pytest.raises(ValueError, match="selected event encounter"):
        begin_combat(selected, RIGHT if selected.pending_event_encounter == LEFT else LEFT)
    with pytest.raises(ValueError, match="finish event encounter"):
        enter_room(selected, RoomKind.COMBAT)
    combat = begin_combat(selected, selected.pending_event_encounter)
    assert combat.encounter_reward is REWARD
    combat.enemy_hp = 0
    with pytest.raises(ValueError, match="cannot be replaced"):
        finish_combat(selected, combat,
                      encounter_reward=EncounterRewardDefinition("other", gold=2))
    finished = finish_combat(selected, combat)
    assert finished.pending_event_encounter is None
    assert finished.pending_relic_rewards == (ANCHOR.key,)
    assert finished.pending_gold_rewards == ()


def test_encoder_contains_probability_combat_and_reward_mechanics():
    tokens = mechanic_tokens(EVENT)
    assert any(token.kind == 220 and token.resource == Resource.LIVING_ENEMIES
               and token.probability == 0.5 for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_RELIC_REWARDS
               for token in tokens)
    with pytest.raises(ValueError, match="event option"):
        EventOptionDefinition("invalid", encounter_pool=(LEFT,))
