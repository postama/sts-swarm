"""Run card packs draw from physical rewards and claim a single option."""

import pytest
from dataclasses import replace

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, Effect, EffectType, EnemyDefinition,
                           RelicDefinition, Resource, RoomKind, RunRegion, Target, Trigger,
                           TriggeredEffect, begin_combat,
                           claim_normal_card_choice, enter_room, equip_relic, new_run,
                           open_normal_card_pack, skip_normal_card_pack)
from spire_rl.game.content.board_game.cards import ANGER, BATTLE_TRANCE, CARDS
from spire_rl.game.content.board_game.relics import MOLTEN_EGG
from spire_rl.game.normal_reward_deck import shuffled_normal_reward_deck


PACKS = RelicDefinition("test-card-packs", (
    TriggeredEffect(Trigger.EQUIP, 1.0, (
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 2, Target.SELF),
    )),
))


def test_card_packs_draw_on_open_and_claim_removes_common_physical_copies():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGGoldenTicket_G",
                                      "BGDeflect", "BGAccuracy"),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline"))
    offered = equip_relic(run, PACKS)
    assert offered.pending_normal_card_packs == 2
    assert offered.pending_normal_card_options == ()
    with pytest.raises(ValueError, match="normal card packs"):
        begin_combat(offered, EnemyDefinition("dummy", 5, 0))

    opened = open_normal_card_pack(offered)
    assert opened.pending_normal_card_options == (
        "BGDeflect", "BGDoppelganger", "BGDeflect")
    assert opened.rare_reward_deck == ("BGAdrenaline", "BGDoppelganger")
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck == ("BGDeflect",)
    assert claimed.normal_reward_deck == ("BGAccuracy", "BGGoldenTicket_G")
    assert claimed.pending_normal_card_packs == 1
    assert claimed.pending_normal_card_options == ()

    next_pack = open_normal_card_pack(claimed)
    assert next_pack.pending_normal_card_options == (
        "BGAccuracy", "BGAdrenaline", "BGAccuracy")
    closed = skip_normal_card_pack(next_pack)
    assert closed.pending_normal_card_packs == 0
    assert closed.deck == claimed.deck
    assert begin_combat(closed, EnemyDefinition("dummy", 5, 0)).player_hp == 10


def test_golden_ticket_claim_removes_rare_copy_and_preserves_ticket():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGGoldenTicket_G",),
                  rare_reward_deck=("BGDoppelganger", "BGAdrenaline"))
    opened = open_normal_card_pack(equip_relic(run, PACKS))
    assert opened.pending_normal_card_options == (
        "BGDoppelganger", "BGAdrenaline", "BGDoppelganger")
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck == ("BGDoppelganger",)
    assert claimed.rare_reward_deck == ("BGAdrenaline",)
    assert claimed.normal_reward_deck == ("BGGoldenTicket_G",)


@pytest.mark.parametrize("index", [0, 1])
def test_same_card_key_in_both_reward_decks_is_claimed_from_its_preview_source(index):
    normal = ("BGDeflect", "BGGoldenTicket_G", "BGAccuracy")
    rare = ("BGDeflect", "BGAdrenaline")
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=normal, rare_reward_deck=rare)
    opened = open_normal_card_pack(equip_relic(run, PACKS))
    assert opened.pending_normal_card_options == ("BGDeflect", "BGDeflect", "BGAccuracy")

    claimed = claim_normal_card_choice(opened, index)
    assert claimed.deck == ("BGDeflect",)
    assert claimed.normal_reward_deck == (normal[1:] if index == 0 else normal)
    assert claimed.rare_reward_deck == (opened.rare_reward_deck if index == 0
                                        else ("BGAdrenaline",))


def test_default_normal_deck_and_encoder_pack_quantity():
    run = new_run((), CARDS, player_hp=10, character=BoardGameClass.IRONCLAD)
    assert run.normal_reward_deck == shuffled_normal_reward_deck(
        BoardGameClass.IRONCLAD, 0)
    resources = {token.resource for token in mechanic_tokens(PACKS)
                 if token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS}
    assert resources == {Resource.NORMAL_REWARD_CARDS, Resource.MASTER_DECK_CARDS}
    with pytest.raises(ValueError, match="normal card packs"):
        Effect(EffectType.OFFER_NORMAL_CARD_PACKS, 0, Target.SELF)


@pytest.mark.parametrize("region,has_egg,upgraded,expected_charges", (
    (RunRegion.EXORDIUM, False, False, ()),
    (RunRegion.EXORDIUM, True, True, (2,)),
    (RunRegion.CITY, False, True, ()),
    (RunRegion.CITY, True, True, (3,)),
))
def test_elite_reward_preview_and_claim_use_source_upgrade_rules(
        region, has_egg, upgraded, expected_charges):
    run = new_run((), {}, player_hp=10, region=region,
                  character=BoardGameClass.IRONCLAD,
                  relics=(MOLTEN_EGG,) if has_egg else (),
                  normal_reward_deck=(ANGER.key, BATTLE_TRANCE.key, ANGER.key))
    offered = replace(enter_room(run, RoomKind.ELITE), pending_normal_card_packs=1)
    opened = open_normal_card_pack(offered)
    assert opened.pending_normal_card_options[0] == ANGER.key
    assert opened.pending_normal_card_preview_keys[0] == (
        ANGER.upgrade.key if upgraded else ANGER.key)
    assert opened.relic_charges == ((3,) if has_egg else ())
    claimed = claim_normal_card_choice(opened, 0)
    assert claimed.deck == (ANGER.upgrade.key if upgraded else ANGER.key,)
    assert claimed.relic_charges == expected_charges
    assert claimed.pending_normal_card_preview_keys == ()
