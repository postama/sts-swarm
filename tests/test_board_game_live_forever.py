import pytest

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           EndTurn, PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.live_forever import CARD, UPGRADED


@pytest.mark.parametrize("option,base_block", ((CARD, 10), (UPGRADED, 15)))
def test_live_forever_choice_receives_dexterity(option, base_block):
    choice = CardDefinition("wish_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(option,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice},
                     player_hp=10, enemy_attack=12)
    state.player_dexterity = 1
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.block == base_block + 1
    after_hit = step(state, EndTurn())
    assert after_hit.player_hp == 10 - max(0, 12 - (base_block + 1))
    assert not option.playable
    assert CARDS[option.key] is option
    assert any(token.effect_type == EffectType.GAIN_BLOCK
               and token.target == Target.SELF
               and token.resource == Resource.PLAYER_BLOCK
               for token in mechanic_tokens(option))
