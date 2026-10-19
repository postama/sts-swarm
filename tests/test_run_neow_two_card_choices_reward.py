"""BGNeowReward's dormant 'V' code offers two normal card choices."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource,
                           claim_normal_card_choice, choose_neow_blessing,
                           new_run, open_normal_card_pack,
                           skip_normal_card_pack)
from spire_rl.game.neow import neow_card_options


def test_two_card_choices_are_separate_physical_packs():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy",
                                      "BGDodgeAndRoll", "BGBackflip",
                                      "BGPrepared", "BGBlur"),
                  rare_reward_deck=("BGAdrenaline", "BGDoppelganger",
                                    "BGStormOfSteel"))
    option = neow_card_options("-V")[0]
    offered = choose_neow_blessing(replace(
        run, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert offered.pending_normal_card_packs == 2
    first = open_normal_card_pack(offered)
    assert first.pending_normal_card_options == (
        "BGDeflect", "BGAccuracy", "BGDodgeAndRoll")
    second = open_normal_card_pack(skip_normal_card_pack(first))
    assert second.pending_normal_card_options == (
        "BGBackflip", "BGPrepared", "BGBlur")
    claimed = claim_normal_card_choice(second, 0)
    assert claimed.deck == ("BGBackflip",)
    assert claimed.pending_normal_card_packs == 0
    assert "BGBackflip" not in claimed.normal_reward_deck


def test_two_card_choices_encode_count_and_master_deck_relationship():
    option = neow_card_options("-V")[0]
    tokens = mechanic_tokens(option)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.resource == Resource.NORMAL_REWARD_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.OFFER_NORMAL_CARD_PACKS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(option).shape == (64,)
