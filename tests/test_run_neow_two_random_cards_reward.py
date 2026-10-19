"""BGNeowReward's dormant 'C' code gains two physical normal cards."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (BoardGameClass, EffectType, Resource,
                           choose_neow_blessing, new_run)
from spire_rl.game.neow import neow_card_options


def test_two_random_normal_cards_rotate_and_leave_physical_deck():
    run = new_run((), {}, player_hp=10, character=BoardGameClass.SILENT,
                  normal_reward_deck=("BGDeflect", "BGAccuracy",
                                      "BGDodgeAndRoll"),
                  rare_reward_deck=("BGAdrenaline", "BGDoppelganger",
                                    "BGStormOfSteel"))
    option = neow_card_options("-C")[0]
    resolved = choose_neow_blessing(replace(
        run, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert resolved.deck == ("BGDeflect", "BGAccuracy")
    assert resolved.normal_reward_deck == ("BGDodgeAndRoll",)
    assert run.deck == ()
    assert run.normal_reward_deck == (
        "BGDeflect", "BGAccuracy", "BGDodgeAndRoll")


def test_two_random_normal_cards_has_shared_typed_input():
    option = neow_card_options("-C")[0]
    tokens = mechanic_tokens(option)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_NORMAL_CARDS
               and token.resource == Resource.NORMAL_REWARD_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_NORMAL_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(option).shape == (64,)
