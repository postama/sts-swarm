import math

import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, PlayQueuedCard, Resource, Target,
                           new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.fame_and_fortune import CARD, UPGRADED


@pytest.mark.parametrize("option,count", ((CARD, 4), (UPGRADED, 5)))
def test_fame_and_fortune_gains_miracles_with_manual_overflow(option, count):
    choice = CardDefinition("wish_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(option,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.miracles = 3
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert (state.miracles, state.energy) == (5, 3 + count - 2)
    assert not option.playable
    assert CARDS[option.key] is option
    assert any(token.effect_type == EffectType.GAIN_MIRACLES
               and token.resource == Resource.MIRACLES
               and token.amount == math.log1p(count)
               for token in mechanic_tokens(option))


def test_fame_and_fortune_autoplay_does_not_convert_excess_to_energy():
    choice = CardDefinition("wish_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.miracles = 5
    state.autoplay_queue = (choice.key,)
    state.autoplay_exhaust_queue = (False,)
    state = step(step(state, PlayQueuedCard()), ChooseCardOption(0))
    assert (state.miracles, state.energy) == (5, 3)
