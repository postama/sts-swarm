import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, STRIKE_RED
from spire_rl.game.content.board_game.cards.become_almighty import CARD, UPGRADED


@pytest.mark.parametrize("option,strength", ((CARD, 1), (UPGRADED, 2)))
def test_become_almighty_is_an_unplayable_wish_option(option, strength):
    choice = CardDefinition("wish_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(option,)),
    ))
    state = new_game(deck=(), cards={**CARDS, choice.key: choice},
                     enemy_hp=10)
    state.hand = [choice.key, STRIKE_RED.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.player_strength == strength
    attacked = step(state, PlayCard(0))
    assert attacked.enemy_hp == 10 - (1 + strength)
    assert not option.playable
    assert CARDS[option.key] is option
    assert any(token.effect_type == EffectType.GAIN_STRENGTH
               and token.target == Target.SELF for token in mechanic_tokens(option))
