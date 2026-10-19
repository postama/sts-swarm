"""BGNeowReward's '+' code grants two physical colorless cards."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import (EffectType, Resource, BoardGameClass,
                           choose_neow_blessing, new_run)
from spire_rl.game.neow import neow_card_options


def test_source_plus_reward_code_gains_two_colorless_cards():
    state = new_run((), {}, player_hp=10,
                    character=BoardGameClass.SILENT,
                    colorless_reward_deck=("BGBlind", "BGFinesse", "BGTrip"))
    option = neow_card_options("-+")[0]
    assert tuple(effect.type for effect in option.rewards) == (
        EffectType.GAIN_RANDOM_COLORLESS_CARDS,)
    resolved = choose_neow_blessing(replace(
        state, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert resolved.deck == ("BGBlind", "BGFinesse")
    assert resolved.colorless_reward_deck == ("BGTrip",)
    assert resolved.neow_blessing_options == ()
    assert state.deck == ()


def test_plus_reward_model_input_reuses_shared_colorless_mechanic():
    option = neow_card_options("-+")[0]
    tokens = mechanic_tokens(option)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.COLORLESS_REWARD_CARDS
               and token.amount == math.log1p(2) for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_RANDOM_COLORLESS_CARDS
               and token.resource == Resource.MASTER_DECK_CARDS for token in tokens)
    assert SemanticEntityEncoder()(option).shape == (64,)
