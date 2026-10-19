"""Pinned BGNeowEvent quick-start die rewards and source roll counts."""

import math
from dataclasses import replace

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, RunRegion,
                           claim_event_card_choice, claim_event_relic,
                           claim_potion_reward, new_run,
                           resolve_neow_quick_start_die,
                           resolve_neow_quick_start_transform,
                           skip_normal_card_pack, start_neow_quick_start_die,
                           start_neow_quick_start_opening)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.relics import ANCHOR
from spire_rl.game.neow import NEOW_QUICK_START_DIE_FACES


def _die(target=RunRegion.CITY):
    strike = CARDS["BGStrike_G"]
    injury = CARDS["BGInjury"]
    state = new_run((strike.key, injury.key),
                    {strike.key: strike, injury.key: injury},
                    player_hp=10, character=BoardGameClass.SILENT,
                    normal_reward_deck=("BGDeflect", "BGAccuracy",
                                        "BGDeflect", "BGAccuracy"),
                    rare_reward_deck=("BGAdrenaline", "BGDoppelganger",
                                      "BGStormOfSteel"),
                    relic_deck=(ANCHOR.key,),
                    relic_catalog={ANCHOR.key: ANCHOR})
    state = replace(state, neow_blessing_offered=True)
    state = start_neow_quick_start_opening(state, target)
    while state.pending_normal_card_packs:
        state = skip_normal_card_pack(state)
    return start_neow_quick_start_die(resolve_neow_quick_start_transform(state))


@pytest.mark.parametrize("target,count", ((RunRegion.CITY, 1),
                                          (RunRegion.BEYOND, 3),
                                          (RunRegion.ENDING, 5)))
def test_die_roll_count_and_visible_face(target, count):
    state = _die(target)
    assert state.neow_die_rounds_remaining == count
    assert state.neow_die_face in range(1, 7)
    with pytest.raises(ValueError, match="completed quick-start transform"):
        start_neow_quick_start_die(state)
    assert _die(target).neow_die_face == state.neow_die_face
    for _ in range(count):
        state = resolve_neow_quick_start_die(replace(state, neow_die_face=6))
    assert state.neow_die_rounds_remaining == 0
    assert state.neow_die_face is None


def test_relic_face_draws_physical_relic_and_waits_for_claim():
    state = replace(_die(RunRegion.BEYOND), neow_die_face=1)
    reward = resolve_neow_quick_start_die(state)
    assert reward.pending_event_relic_key == ANCHOR.key
    assert reward.neow_die_rounds_remaining == 2
    with pytest.raises(ValueError, match="previous Neow die reward"):
        resolve_neow_quick_start_die(reward)
    claimed = claim_event_relic(reward)
    assert ANCHOR in claimed.relics


def test_optional_transform_and_remove_include_purgeable_curse():
    state = _die()
    skipped = resolve_neow_quick_start_die(replace(state, neow_die_face=2))
    assert skipped.deck == state.deck
    transformed = resolve_neow_quick_start_die(replace(state, neow_die_face=2), 1)
    assert transformed.deck[1] != "BGInjury"
    removed = resolve_neow_quick_start_die(replace(state, neow_die_face=6), 1)
    assert removed.deck == state.deck[:1]
    assert resolve_neow_quick_start_die(replace(state, neow_die_face=6)).deck == state.deck


def test_gold_card_and_potion_faces_queue_claimable_rewards():
    state = _die()
    card = resolve_neow_quick_start_die(replace(state, neow_die_face=3))
    assert card.gold == state.gold + 1
    assert len(card.pending_event_card_options) == 2
    assert claim_event_card_choice(card, 0).deck[-1] in card.pending_event_card_options
    potion = resolve_neow_quick_start_die(replace(state, neow_die_face=4))
    assert potion.gold == state.gold + 2
    assert len(potion.pending_potion_rewards) == 1
    assert not claim_potion_reward(potion, 0).pending_potion_rewards


def test_upgrade_face_requires_eligible_choice_and_invalid_inputs_do_not_roll():
    state = replace(_die(), neow_die_face=5)
    upgraded = resolve_neow_quick_start_die(state, 0)
    assert upgraded.deck[0] != state.deck[0]
    assert upgraded.neow_die_face is None
    with pytest.raises(ValueError, match="no Neow die face"):
        resolve_neow_quick_start_die(upgraded)
    with pytest.raises(ValueError, match="upgradable cards"):
        resolve_neow_quick_start_die(state, 1)
    with pytest.raises(ValueError, match="does not select"):
        resolve_neow_quick_start_die(replace(state, neow_die_face=1), 0)


def test_all_die_faces_have_typed_mechanics_and_optional_choice():
    assert len(NEOW_QUICK_START_DIE_FACES) == 6
    assert [tuple(effect.type for effect in face.effects)
            for face in NEOW_QUICK_START_DIE_FACES.values()] == [
                (EffectType.GAIN_RANDOM_RELIC,),
                (EffectType.TRANSFORM_MASTER_DECK_CARDS,),
                (EffectType.GAIN_GOLD, EffectType.OFFER_NORMAL_CARD_CHOICE),
                (EffectType.GAIN_GOLD, EffectType.GAIN_RANDOM_POTIONS),
                (EffectType.UPGRADE_MASTER_DECK_CARDS,),
                (EffectType.REMOVE_MASTER_DECK_CARDS,)]
    tokens = mechanic_tokens(NEOW_QUICK_START_DIE_FACES[4])
    assert [token.amount for token in tokens if token.effect_type] == [
        math.log1p(2), math.log1p(1)]
    assert next(token for token in tokens if token.kind == 238).probability == 1 / 6
    assert any(token.kind == 239 for token in
               mechanic_tokens(NEOW_QUICK_START_DIE_FACES[2]))
    assert SemanticEntityEncoder()(tuple(NEOW_QUICK_START_DIE_FACES.values())).shape == (6, 64)
