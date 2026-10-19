"""Sapphire Key choices are linked to source relic rewards."""

import math

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (ActKey, EffectType, EncounterRewardDefinition,
                           EnemyDefinition, Resource, RoomKind, begin_combat,
                           claim_relic_reward, claim_sapphire_key, enter_room,
                           finish_combat, new_run, skip_relic_reward,
                           skip_sapphire_key)
from spire_rl.game.act_keys import (SAPPHIRE_KEY_ELITE_CHOICE,
                                    SAPPHIRE_KEY_TREASURE_CHOICE)
from spire_rl.game.content.board_game.relics import ANCHOR


def _run(*, act_keys=frozenset()):
    return new_run((), {}, player_hp=10,
                   relic_deck=(ANCHOR.key,),
                   relic_catalog={ANCHOR.key: ANCHOR},
                   act_keys=act_keys)


def test_treasure_key_and_relic_are_mutually_exclusive():
    offered = enter_room(_run(), RoomKind.TREASURE)
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    assert offered.pending_sapphire_key
    assert offered.pending_sapphire_relic_index == 0
    key = claim_sapphire_key(offered)
    assert key.act_keys == frozenset({ActKey.SAPPHIRE})
    assert key.relics == () and key.pending_relic_rewards == ()
    assert not key.pending_sapphire_key
    with pytest.raises(ValueError, match="no Sapphire Key"):
        claim_sapphire_key(key)
    relic = claim_relic_reward(offered, 0)
    assert relic.relics == (ANCHOR,)
    assert relic.act_keys == frozenset()
    assert not relic.pending_sapphire_key
    assert not enter_room(_run(act_keys=frozenset({ActKey.SAPPHIRE})),
                          RoomKind.TREASURE).pending_sapphire_key


def test_skipping_either_offer_preserves_the_other_choice():
    offered = enter_room(_run(), RoomKind.TREASURE)
    skipped_relic = skip_relic_reward(offered, 0)
    assert skipped_relic.pending_relic_rewards == ()
    assert skipped_relic.pending_sapphire_key
    assert skipped_relic.pending_sapphire_relic_index is None
    with pytest.raises(ValueError, match="Sapphire Key choice"):
        enter_room(skipped_relic, RoomKind.EVENT)
    assert claim_sapphire_key(skipped_relic).act_keys == frozenset({ActKey.SAPPHIRE})
    declined_key = skip_sapphire_key(offered)
    assert declined_key.pending_relic_rewards == (ANCHOR.key,)
    assert not declined_key.pending_sapphire_key
    assert claim_relic_reward(declined_key, 0).relics == (ANCHOR,)


def test_elite_relic_reward_can_be_traded_for_sapphire_key():
    entered = enter_room(_run(), RoomKind.ELITE)
    combat = begin_combat(entered, EnemyDefinition("probe elite", 1, 0))
    combat.enemy_hp = 0
    reward = EncounterRewardDefinition("elite relic probe", relic=True)
    offered = finish_combat(entered, combat, encounter_reward=reward)
    assert offered.pending_relic_rewards == (ANCHOR.key,)
    assert offered.pending_sapphire_key
    assert offered.pending_sapphire_relic_index == 0
    taken = claim_sapphire_key(offered)
    assert taken.act_keys == frozenset({ActKey.SAPPHIRE})
    assert taken.relics == ()
    assert taken.pending_relic_reward_source is None
    assert claim_relic_reward(offered, 0).act_keys == frozenset()
    already_keyed = enter_room(_run(act_keys=frozenset({ActKey.SAPPHIRE})),
                               RoomKind.ELITE)
    other = begin_combat(already_keyed, EnemyDefinition("probe elite", 1, 0))
    other.enemy_hp = 0
    assert not finish_combat(already_keyed, other,
                             encounter_reward=reward).pending_sapphire_key


def test_elite_without_relic_reward_has_no_sapphire_offer():
    entered = enter_room(_run(), RoomKind.ELITE)
    combat = begin_combat(entered, EnemyDefinition("probe elite", 1, 0))
    combat.enemy_hp = 0
    finished = finish_combat(
        entered, combat, encounter_reward=EncounterRewardDefinition("no relic"))
    assert finished.pending_relic_rewards == ()
    assert not finished.pending_sapphire_key


def test_key_choice_inputs_show_room_relic_cost_and_key_gain():
    for choice, room in ((SAPPHIRE_KEY_ELITE_CHOICE, RoomKind.ELITE),
                         (SAPPHIRE_KEY_TREASURE_CHOICE, RoomKind.TREASURE)):
        tokens = mechanic_tokens(choice)
        assert any(token.kind == 257 and token.room_kind == room
                   and token.resource == Resource.RUN_ROOM for token in tokens)
        assert any(token.kind == 258
                   and token.resource == Resource.RELIC_REWARD_OPTIONS
                   and token.amount == math.log1p(1) for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ACT_KEY
                   and token.resource == Resource.ACT_KEYS
                   and token.act_key == ActKey.SAPPHIRE for token in tokens)
    assert SemanticEntityEncoder()((SAPPHIRE_KEY_ELITE_CHOICE,
                                    SAPPHIRE_KEY_TREASURE_CHOICE)).shape == (2, 64)
