from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (CardDefinition, Effect, EffectType, PlayCard, Target,
                           Trigger, UseRelic, new_game, step)
from spire_rl.game.content.board_game.relics import BLUE_CANDLE


CARD = CardDefinition("on-exhaust-energy", 1, (), exhaust=True,
                      on_exhaust_effects=(Effect(EffectType.GAIN_ENERGY, 2, Target.SELF),))


def test_on_exhaust_effect_fires_when_card_is_played_or_relic_exhausts_it():
    cards = {CARD.key: CARD}
    played = new_game(deck=(CARD.key,), cards=cards, hand_size=1)
    after_play = step(played, PlayCard(0))
    assert after_play.energy == played.energy + 1
    assert after_play.exhaust_pile == [CARD.key]

    targeted = new_game(deck=(CARD.key,), cards=cards, hand_size=1,
                        relics=(BLUE_CANDLE,))
    after_relic = step(targeted, UseRelic(0, (0,)))
    assert after_relic.energy == targeted.energy + 2
    assert after_relic.exhaust_pile == [CARD.key]


def test_card_specific_exhaust_effect_is_encoded():
    tokens = mechanic_tokens(CARD)
    assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
    assert any(token.effect_type == EffectType.GAIN_ENERGY
               and token.amount > 0 for token in tokens)
