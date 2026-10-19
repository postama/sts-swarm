"""BGNeowReward's dormant '8' branch gains eight Gold."""

import math
from dataclasses import replace

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game import EffectType, Resource, choose_neow_blessing, new_run
from spire_rl.game.neow import neow_card_options


def test_eight_gold_reward_uses_shared_gold_state_and_model_quantity():
    option = neow_card_options("-8")[0]
    run = new_run((), {}, player_hp=10, gold=2)
    resolved = choose_neow_blessing(replace(
        run, neow_blessing_offered=True,
        neow_blessing_options=(option,)), 0)
    assert resolved.gold == 10 and run.gold == 2
    tokens = mechanic_tokens(option)
    assert any(token.effect_type == EffectType.GAIN_GOLD
               and token.resource == Resource.PLAYER_GOLD
               and token.amount == math.log1p(8) for token in tokens)
    assert SemanticEntityEncoder()(option).shape == (64,)
