import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, Resource, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.gremlin_horn_draw_a_card import CARD
from spire_rl.game.content.board_game.relics.gremlin_horn import RELIC


def test_gremlin_horn_draw_option_draws_one_card_and_is_registered():
    assert CARDS[CARD.key] is CARD and not CARD.playable
    assert RELIC.die_ability_options[0] is CARD.effects
    filler = CardDefinition("filler", 0, ())
    choice = CardDefinition("choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice, filler.key: filler})
    state.draw_pile = [filler.key]
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.hand == [filler.key]
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.resource == Resource.DRAW_PILE_CARDS
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(CARD))


def test_gremlin_horn_draw_option_respects_no_draw():
    filler = CardDefinition("filler", 0, ())
    choice = CardDefinition("choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice, filler.key: filler})
    state.draw_pile = [filler.key]
    state.hand = [choice.key]
    state.no_draw = True
    selected = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert selected.hand == []
    assert selected.draw_pile == [filler.key]
