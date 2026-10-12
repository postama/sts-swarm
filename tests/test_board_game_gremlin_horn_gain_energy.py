from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, ChooseCardOption, Effect, EffectType,
                           PlayCard, Target, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS
from spire_rl.game.content.board_game.cards.gremlin_horn_gain_energy import CARD
from spire_rl.game.content.board_game.relics.gremlin_horn import RELIC as GREMLIN_HORN
from spire_rl.game.content.board_game.relics.snecko_eye import RELIC as SNECKO_EYE


def test_gremlin_horn_energy_option_is_shared_by_both_relics():
    assert CARDS[CARD.key] is CARD and not CARD.playable
    assert GREMLIN_HORN.die_ability_options[1] is CARD.effects
    assert SNECKO_EYE.die_ability_options[1] is CARD.effects
    choice = CardDefinition("choice_fixture", 0, (
        Effect(EffectType.CHOOSE_CARD_OPTION, 0, Target.SELF,
               options=(CARD,)),
    ))
    state = new_game(deck=(), cards={choice.key: choice})
    state.energy = 1
    state.hand = [choice.key]
    state = step(step(state, PlayCard(0)), ChooseCardOption(0))
    assert state.energy == 2
    assert any(token.effect_type == EffectType.GAIN_ENERGY
               for token in mechanic_tokens(CARD))
