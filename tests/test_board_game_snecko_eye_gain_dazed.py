import math

from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, CardKind, ChooseCardOption, Effect,
                           EffectType, PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.dazed import CARD as DAZED
from spire_rl.game.content.board_game.cards.snecko_eye_gain_dazed import CARD
from spire_rl.game.content.board_game.relics.snecko_eye import RELIC


def test_snecko_eye_dazed_option_adds_status_to_draw_top():
    assert CARDS[CARD.key] is CARD and not CARD.playable
    assert RELIC.die_ability_options[2] is CARD.effects
    choice = CardDefinition("choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.draw_pile[-1] == DAZED.key
    assert state.cards[DAZED.key] is DAZED
    assert any(token.effect_type == EffectType.ADD_TO_DRAW_TOP
               and token.card_kind == CardKind.STATUS
               and token.amount == math.log1p(1)
               for token in mechanic_tokens(CARD))
