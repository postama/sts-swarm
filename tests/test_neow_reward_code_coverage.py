"""Every getRewardFromChar branch in pinned BGNeowReward has a definition."""

from spire_rl.encoding.entity_encoder import SemanticEntityEncoder, mechanic_tokens
from spire_rl.game.neow import _REWARDS, neow_card_options


def test_pinned_neow_reward_character_inventory_is_structured():
    # BGNeowReward.getRewardFromChar at 6001b5c; some codes are not present
    # in BGNeowEvent.blessing's current 20-card draw list.
    source_codes = frozenset("458XrRtTuUcCP?!%=+VW)")
    assert len(source_codes) == 21
    assert frozenset(_REWARDS) == source_codes
    options = tuple(neow_card_options(f"-{code}")[0]
                    for code in sorted(source_codes))
    assert all(option.rewards and mechanic_tokens(option) for option in options)
    assert SemanticEntityEncoder()(options).shape == (21, 64)
