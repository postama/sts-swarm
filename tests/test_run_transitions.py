"""Run transitions keep master-deck and acquisition effects separate from combat."""

import pytest

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, Effect, EffectType,
                           EnemyDefinition, RelicDefinition, Resource, RoomKind,
                           RunRegion, Target, Trigger, TriggeredEffect,
                           advance_region, begin_combat, enter_room, equip_relic,
                           new_run, remove_deck_card)


CURSE = CardDefinition("run-test-curse", -1, (), playable=False,
                       card_kind=CardKind.CURSE,
                       on_master_deck_remove_effects=(
                           Effect(EffectType.LOSE_HP, 2, Target.SELF),))
COIN = RelicDefinition("run-test-coin", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.GAIN_GOLD, 10, Target.SELF),
    )),
))


def test_removing_one_duplicate_resolves_hp_loss_and_changes_next_combat():
    state = new_run((CURSE.key, CURSE.key), {CURSE.key: CURSE}, player_hp=5)
    changed = remove_deck_card(state, 0)
    assert (state.deck, state.player_hp) == ((CURSE.key, CURSE.key), 5)
    assert (changed.deck, changed.player_hp) == ((CURSE.key,), 3)
    combat = begin_combat(changed, EnemyDefinition("test-enemy", 5, 0))
    assert combat.player_hp == 3
    assert sum(zone.count(CURSE.key) for zone in
               (combat.hand, combat.draw_pile, combat.discard_pile)) == 1


def test_equip_trigger_grants_gold_once_and_is_carried_into_combat():
    state = new_run((), {}, player_hp=10, gold=3)
    equipped = equip_relic(state, COIN)
    assert (state.gold, state.relics) == (3, ())
    assert (equipped.gold, equipped.relics) == (13, (COIN,))
    combat = begin_combat(equipped, EnemyDefinition("test-enemy", 5, 0))
    assert combat.player_gold == 13
    with pytest.raises(ValueError):
        equip_relic(equipped, COIN)


def test_master_deck_removal_has_distinct_model_input():
    tokens = mechanic_tokens(CURSE)
    assert any(token.kind == 145 and token.trigger == Trigger.MASTER_DECK_CARD_REMOVED
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert any(token.effect_type == EffectType.LOSE_HP
               and token.resource == Resource.PLAYER_HP for token in tokens)
    assert SemanticEntityEncoder(embedding_dim=16, layers=1)(CURSE).shape == (16,)


def test_invalid_run_transition_and_unknown_effect_fail_explicitly():
    state = new_run((CURSE.key,), {CURSE.key: CURSE}, player_hp=1)
    with pytest.raises(IndexError):
        remove_deck_card(state, 1)
    defeated = remove_deck_card(state, 0)
    assert defeated.player_hp == 0
    with pytest.raises(ValueError, match="defeated player"):
        enter_room(defeated, RoomKind.COMBAT)
    with pytest.raises(ValueError, match="defeated player"):
        advance_region(defeated, RunRegion.CITY)
    with pytest.raises(ValueError):
        begin_combat(defeated, EnemyDefinition("test-enemy", 5, 0))
    unsupported = CardDefinition("unsupported", -1, (), playable=False,
                                 on_master_deck_remove_effects=(
                                     Effect(EffectType.GAIN_BLOCK, 1, Target.SELF),))
    run = new_run((unsupported.key,), {unsupported.key: unsupported}, player_hp=5)
    with pytest.raises(NotImplementedError):
        remove_deck_card(run, 0)
