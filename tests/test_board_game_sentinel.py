from spire_rl.encoding.entity_encoder import mechanic_tokens
from spire_rl.game import (EffectType, PlayCard, Resource, Target, Trigger,
                           UsePotion, UseRelic, new_game, step)
from spire_rl.game.content.board_game.cards import CARDS, SENTINEL
from spire_rl.game.content.board_game.potions import ELIXIR
from spire_rl.game.content.board_game.relics import BLUE_CANDLE


def test_sentinel_play_gains_block_and_exhaust_grants_energy():
    for card, block, energy in ((SENTINEL, 2, 2),
                                (SENTINEL.upgraded(), 3, 3)):
        played = new_game(deck=(card.key,), cards=CARDS, hand_size=1)
        after_play = step(played, PlayCard(0))
        assert after_play.block == block
        assert after_play.energy == played.energy - 1
        assert after_play.discard_pile == [card.key]

        exhausted = new_game(deck=(card.key,), cards=CARDS, hand_size=1,
                             relics=(BLUE_CANDLE,))
        after_relic = step(exhausted, UseRelic(0, (0,)))
        assert after_relic.energy == exhausted.energy + energy
        assert after_relic.exhaust_pile == [card.key]


def test_sentinel_exhaust_works_through_elixir():
    state = new_game(deck=(SENTINEL.key,), cards=CARDS, hand_size=1,
                     potions=(ELIXIR,))
    result = step(state, UsePotion(0, (0,)))
    assert result.energy == state.energy + 2
    assert result.exhaust_pile == [SENTINEL.key]


def test_sentinel_encoder_distinguishes_play_and_exhaust_effects():
    for card in (SENTINEL, SENTINEL.upgraded()):
        tokens = mechanic_tokens(card)
        assert any(token.effect_type == EffectType.GAIN_BLOCK
                   and token.target == Target.ANY_PLAYER
                   and token.resource == Resource.PLAYER_BLOCK
                   for token in tokens)
        assert any(token.trigger == Trigger.CARD_EXHAUST for token in tokens)
        assert any(token.effect_type == EffectType.GAIN_ENERGY
                   and token.target == Target.SELF
                   and token.resource == Resource.ENERGY
                   for token in tokens)
