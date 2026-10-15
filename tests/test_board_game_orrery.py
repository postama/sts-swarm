"""Orrery grants the four packs printed in its board-game description."""

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource, Trigger,
                           claim_normal_card_choice, equip_relic, new_run,
                           open_normal_card_pack, skip_normal_card_pack)
from spire_rl.game.content.board_game.relics import ORRERY, RELICS


def test_orrery_uses_immediately_then_offers_four_card_packs():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy", "BGSlice"),
                  rare_reward_deck=("BGDoppelganger",))
    equipped = equip_relic(run, ORRERY)
    assert equipped.pending_normal_card_packs == 4
    assert ORRERY not in equipped.relics
    opened = open_normal_card_pack(equipped)
    assert opened.pending_normal_card_options == (
        "BGDeflect", "BGAccuracy", "BGSlice")
    claimed = claim_normal_card_choice(opened, 1)
    assert claimed.deck == ("BGAccuracy",)
    assert claimed.pending_normal_card_packs == 3
    for _ in range(3):
        claimed = skip_normal_card_pack(claimed)
    assert claimed.pending_normal_card_packs == 0
    assert claimed.deck == ("BGAccuracy",)


def test_orrery_registered_with_pack_count_and_acquisition_resource():
    assert RELICS[ORRERY.key] is ORRERY
    assert ORRERY.triggered_effects[0].trigger == Trigger.EQUIP
    effects = ORRERY.triggered_effects[0].effects
    assert effects[0].amount == 4
    resources = {token.resource for token in mechanic_tokens(ORRERY)
                 if token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS}
    assert resources == {Resource.NORMAL_REWARD_CARDS, Resource.MASTER_DECK_CARDS}
