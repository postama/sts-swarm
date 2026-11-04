import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.snecko_eye_draw_two_cards import CARD
from spire_rl.game.content.board_game.relics.snecko_eye import RELIC


def test_snecko_eye_draw_option_draws_two_and_is_shared_with_die_two():
    assert CARDS[CARD.key] is CARD and not CARD.playable
    assert RELIC.die_ability_options[0] is CARD.effects
    assert RELIC.die_two_ability_effects is CARD.effects
    filler = CardDefinition("filler", 0, ())
    choice = CardDefinition("choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice, filler.key: filler})
    state.draw_pile = [filler.key, filler.key]
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.hand == [filler.key, filler.key]
    assert any(token.effect_type == EffectType.DRAW_CARDS
               and token.amount == math.log1p(2)
               for token in mechanic_tokens(CARD))
